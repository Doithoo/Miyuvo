import AVFoundation
import XCTest

@testable import Miyuvo

final class OfflineTests: XCTestCase {
  func testValidationAndNames() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    var options = DownloadOptions()
    options.folder = root
    options.grouped = true
    var song = Catalog.stations[0]
    song.name = "../../a:b"
    song.duration = 220
    let base = options.base(song, group: "../..")
    XCTAssertEqual(base.deletingLastPathComponent().deletingLastPathComponent().path, root.path)
    let file = root.appending(path: "test.wav")
    let reply = HTTPURLResponse(
      url: song.url!, statusCode: 200, httpVersion: nil, headerFields: [:])!
    try Data("html".utf8).write(to: file)
    XCTAssertThrowsError(try DownloadFile.validate(file, response: reply, song: song))
    try writeAudio(file)
    XCTAssertThrowsError(try DownloadFile.validate(file, response: reply, song: song))
    song.duration = 2
    XCTAssertEqual(try DownloadFile.validate(file, response: reply, song: song).0, "wav")
    let first = try DownloadFile.save(file, base: base, ext: "wav")
    try writeAudio(file)
    let second = try DownloadFile.save(file, base: base, ext: "wav")
    XCTAssertNotEqual(first, second)
    XCTAssertFalse(DownloadFile.audius(["is_downloadable": true, "is_download_gated": true]))
  }
  private func writeAudio(_ url: URL) throws {
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88200)!
    buffer.frameLength = buffer.frameCapacity
    for i in 0..<2 { buffer.floatChannelData![i].initialize(repeating: 0, count: 88200) }
    try file.write(from: buffer)
  }
  func testTaggedAudioRoundtrip() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let source = folder.appending(path: "source.m4a")
    let output = folder.appending(path: "tagged.m4a")
    do {
      let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2,
      ]
      let audio = try AVAudioFile(forWriting: source, settings: settings)
      let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 88200)!
      buffer.frameLength = 88200
      for i in 0...1 { buffer.floatChannelData![i].initialize(repeating: 0, count: 88200) }
      try audio.write(from: buffer)
    }
    let original = try Data(contentsOf: source)
    var song = Catalog.stations[0]
    song.duration = 2
    song.name = "Music"
    try await TaggedAudio.write(song, from: source, to: output)
    let imported = await LocalFiles.scan([output])
    XCTAssertEqual(imported.first?.name, song.name)
    XCTAssertEqual(imported.first?.artist, song.artist)
    XCTAssertEqual(imported.first?.album, song.album)
    XCTAssertEqual(try Data(contentsOf: source), original)
  }
  @MainActor func testDownloadIndicatorUsesFileAvailability() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Library(root: root).downloads
    let song = LX.song(source: "wy", name: "Test", artist: "A", duration: 2, meta: ["songId": 123])
    let file = root.appending(path: "audio.wav")
    XCTAssertEqual(store.displayState(for: song.id), .idle)
    try writeAudio(file)
    try store.persist([OfflineTrack(song: song, file: file, bytes: 200)])
    XCTAssertEqual(store.displayState(for: song.id), .saved(file))
    XCTAssertTrue(store.displayState(for: song.id).actionLabel.contains("Finder"))
    try FileManager.default.removeItem(at: file)
    XCTAssertEqual(store.displayState(for: song.id), .missing)
    XCTAssertTrue(store.displayState(for: song.id).actionLabel.contains("重新下载"))
  }

  @MainActor func testDownloadIndicatorPrioritizesRetryOverStaleRecord() {
    let song = LX.song(source: "wy", name: "Test", artist: "A", duration: 2, meta: ["songId": 123])
    let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let old = OfflineTrack(song: song, file: file, bytes: 200)
    var job = Downloads.Job(song: song, group: nil)
    XCTAssertEqual(TrackDownloadState(job: job, record: old), .pending)
    job.error = "传输失败"
    XCTAssertEqual(TrackDownloadState(job: job, record: old), .failed)
    job.paused = true
    XCTAssertEqual(TrackDownloadState(job: job, record: old), .paused)
    XCTAssertEqual(TrackDownloadState(job: nil, record: old), .missing)
  }

  @MainActor func testOfflineIdentity() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    let file = root.appending(path: "audio.wav")
    try writeAudio(file)
    let song = LX.song(source: "wy", name: "Test", artist: "A", duration: 2, meta: ["songId": 123])
    library.downloads.ask([song, song, Catalog.stations[0]])
    XCTAssertEqual(library.downloads.pending.count, 1)
    try library.downloads.persist([OfflineTrack(song: song, file: file, bytes: 200)])
    let restored = Library(root: root)
    let player = Player(restored, system: false)
    defer { player.shutdown() }
    player.play([song])
    try await Task.sleep(for: .milliseconds(520))
    XCTAssertEqual(player.route, "已下载")
    XCTAssertGreaterThan(player.progress.elapsed, 0)
    player.seek(1.15)
    try await Task.sleep(for: .milliseconds(140))
    XCTAssertGreaterThan(player.progress.elapsed, 1.1)
    XCTAssertEqual(restored.data.recent.first?.id, song.id)
    let smart = Playlist(name: "Saved", rule: SmartRule(pool: .downloads))
    XCTAssertEqual(restored.data.tracks(in: smart, downloads: restored.downloads.saved), [song])
    XCTAssertEqual(player.current?.id, song.id)
    try restored.downloads.remove(restored.downloads.records[0], trash: false)
    XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    XCTAssertNil(restored.downloads.file(song))
  }
  @MainActor func testDownloadNetwork() async throws {
    guard ProcessInfo.processInfo.environment["MIYUVO_DOWNLOAD_TEST"] != nil else {
      throw XCTSkip("Optional public download")
    }
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    library.downloads.options.artwork = false
    let data = try await Catalog.request(
      "https://api.audius.co/v1/tracks/trending", ["limit": "30", "app_name": "Miyuvo"])
    let rows = (try JSONSerialization.jsonObject(with: data) as! Fields)["data"] as! [Fields]
    let ids = Set(rows.filter(DownloadFile.audius).map { $0.str("id") })
    let song = try XCTUnwrap(
      try Catalog.audiusSongs(data).filter { ids.contains(String($0.id.dropFirst(3))) }.min {
        $0.duration < $1.duration
      })
    library.downloads.ask([song])
    library.downloads.enqueue()
    for _ in 0..<180
    where library.downloads.jobs.first != nil && library.downloads.jobs.first?.error == nil {
      try await Task.sleep(for: .milliseconds(400))
    }
    let file = try XCTUnwrap(
      library.downloads.file(song), library.downloads.jobs.first?.error ?? "Timeout")
    XCTAssertNotNil(LocalAudio.read(file))
  }
}
