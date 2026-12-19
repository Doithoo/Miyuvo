import AVFoundation
import XCTest

@testable import Miyuvo

final class MiyuvoTests: XCTestCase {
  func testLyrics() {
    let lines = Line.parse("[ar:歌手]\n[00:13.2][01:03.120]回声\n[00:02.0]起点")
    XCTAssertEqual(lines.map(\.text), ["起点", "回声", "回声"])
    XCTAssertEqual(lines.map(\.time), [2, 13.2, 63.12])
    XCTAssertEqual(clock(.infinity), "0:00")
  }
  func testPlaylistMerge() {
    var value = CollectionData()
    let a = Catalog.stations[0]
    let b = Catalog.stations[1]
    value.merge([Playlist(id: "lx:love", name: "旧歌单", songs: [a])])
    value.merge([Playlist(id: "lx:love", name: "旧歌单", songs: [a, b])])
    XCTAssertEqual(value.lists.count, 1)
    XCTAssertEqual(value.lists[0].songs, [a, b])
    value.likes = [a]
    XCTAssertEqual(value.search("groove"), [a])
  }
  func testURL() {
    XCTAssertNil(Resolution.webURL("file:///tmp/a"))
    XCTAssertNil(Resolution.webURL("data:audio/mp3,abc"))
    XCTAssertNotNil(Resolution.webURL("https://example.com/demo.mp3"))
  }

  @MainActor func testLibrary() {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let lib = Library(root: dir)
    let a = Catalog.stations[0]
    lib.like(a)
    lib.record(a)
    lib.record(a)
    lib.create("本地测试")
    lib.add(a, to: lib.data.lists[0])
    lib.flush()
    let copy = Library(root: dir)
    XCTAssertEqual(copy.data.lists.first?.songs, [a])
    XCTAssertEqual(copy.data.recent, [a])
    XCTAssertTrue(copy.liked(a))
    copy.like(a)
    XCTAssertFalse(copy.liked(a))
    copy.flush()
  }

  @MainActor func testFilePlayback() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let library = Library(root: dir)
    let file = dir.appending(path: "test.wav")
    do {
      let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
      let wav = try AVAudioFile(forWriting: file, settings: format.settings)
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 4)!
      buffer.frameLength = buffer.frameCapacity
      buffer.floatChannelData![0].initialize(repeating: 0, count: Int(buffer.frameLength))
      try wav.write(from: buffer)
    }
    let songs = await LocalFiles.scan([dir, file])
    XCTAssertEqual(songs.count, 1)
    let player = Player(library, system: false)
    defer { player.shutdown() }
    player.play(songs)
    try await Task.sleep(for: .seconds(1.6))
    XCTAssertGreaterThan(player.progress.elapsed, 0)
    XCTAssertEqual(library.data.recent.count, 1)
    player.toggle()
    XCTAssertFalse(player.playing)
    player.seek(2)
    XCTAssertEqual(player.progress.elapsed, 2)
    player.toggle()
    XCTAssertTrue(player.playing)
    player.enqueue(Catalog.stations[0])
    XCTAssertEqual(player.queue.count, 2)
  }

  func testLXReadOnly() throws {
    guard ProcessInfo.processInfo.environment["MIYUVO_LX_TEST"] != nil else {
      throw XCTSkip("Optional LX fixture")
    }
    let lists = try LX.lists()
    print("LX list entries", lists.flatMap(\.songs).count)
    XCTAssertFalse(lists.isEmpty)
    for source in try LX.sources() { XCTAssertFalse(try source.decoded().isEmpty) }
  }

  func testOnlineCatalogs() async throws {
    guard ProcessInfo.processInfo.environment["MIYUVO_ONLINE_TEST"] != nil else {
      throw XCTSkip("Online")
    }
    await withTaskGroup(of: Void.self) { group in
      for mix in Mix.all + [.sunset] {
        group.addTask {
          do {
            let tracks = try await Catalog.audius(mix: mix)
            print(mix.genre, tracks.count)
            XCTAssertFalse(tracks.isEmpty, mix.genre)
          } catch { XCTFail("\(mix.genre) \(error)") }
        }
      }
      for provider in [Provider.kw, .wy, .audius] {
        group.addTask {
          do {
            let tracks = try await Catalog.search(
              provider == .audius ? "piano" : "晴天", in: provider)
            print(provider, tracks.count)
            XCTAssertFalse(tracks.isEmpty)
          } catch { XCTFail("\(provider) \(error)") }
        }
      }
    }
  }

  @MainActor func testStreaming() async throws {
    guard ProcessInfo.processInfo.environment["MIYUVO_ONLINE_TEST"] != nil else {
      throw XCTSkip("Online")
    }
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let lib = Library(root: dir)
    let player = Player(lib, system: false)
    defer { player.shutdown() }
    let tracks = try await Catalog.audius(mix: .sunset)
    for song in [try XCTUnwrap(tracks.first), Catalog.stations[0]] {
      lib.notice = nil
      player.play([song])
      for _ in 0..<65 {
        try await Task.sleep(for: .milliseconds(500))
        if lib.notice != nil || player.progress.elapsed > 0.6 { break }
      }
      print(song.source, player.progress.elapsed, lib.notice ?? "no error")
      XCTAssertGreaterThan(player.progress.elapsed, 0, song.source)
    }
  }
}
