import AVFoundation
import XCTest

@testable import Miyuvo

@MainActor final class ReviewRegressionTests: XCTestCase {
  func track(_ id: String) -> Song {
    Song(
      id: id, name: "Song " + id, artist: "Band", album: "Album", art: "", duration: 120, url: nil,
      source: "wy", meta: "{}")
  }
  func testOfflineAndFollow() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let lib = Library(root: root)
    defer { lib.flush() }
    let a = track("a")
    let b = track("b")
    let c = track("c")
    let shelf = Shelf.highlights(.wy)[0]
    lib.saveShelf(shelf, songs: [a, b])
    lib.editList(shelf.id) {
      $0.following = shelf
      $0.songs = [b]
    }
    XCTAssertEqual(lib.missingFromSavedShelf(shelf, songs: [a, b, c]), [c])
    let file = root.appending(path: "track.wav")
    var local = a
    local.id = "local"
    local.source = "local"
    local.url = file
    local.meta = nil
    lib.data.local = [local]
    XCTAssertNil(lib.downloads.file(local))
    try Data([0, 1, 2]).write(to: file)
    lib.downloads.ask([a])
    XCTAssertTrue(lib.downloads.pending.isEmpty)
    try FileManager.default.removeItem(at: file)
    lib.downloads.ask([a])
    XCTAssertEqual(lib.downloads.pending, [a])
    try lib.downloads.persist([OfflineTrack(song: b, file: file, bytes: 5_000_000)])
    XCTAssertEqual(lib.downloads.diskUsage.audio, 0)
    XCTAssertFalse(Page.discover.requiresNetwork)
  }
  func testBadMediaFallsBackOnlyToTrustedScripts() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let lib = Library(root: root)
    let player = Player(lib, system: false)
    defer {
      player.shutdown()
      try? FileManager.default.removeItem(at: root)
    }
    lib.scripts = ["a", "b", "c"].map { Script(id: $0, name: $0, script: "mock") }
    lib.activeID = "a"
    lib.fallbackIDs = ["b"]
    let file = root.appending(path: "silence.wav")
    do {
      let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
      let audio = try AVAudioFile(forWriting: file, settings: format.settings)
      let data = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 4)!
      data.frameLength = data.frameCapacity
      data.floatChannelData![0].initialize(repeating: 0, count: Int(data.frameLength))
      try audio.write(from: data)
    }
    var calls = [String]()
    player.resolveStream = { r in
      calls.append(r.source.id)
      return Resolution.Stream(
        url: r.source.id == "a" ? root.appending(path: "missing.wav") : file, route: r.source.name)
    }
    var song = track("demo")
    song.source = "kw"
    song.duration = 4
    player.play([song])
    for _ in 0..<50 where lib.successes["b"] == nil {
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertEqual(calls, ["a", "b"])
    XCTAssertNotNil(lib.successes["b"])
    XCTAssertTrue(lib.attempts.contains { $0.stage == "起播" && $0.result == "失败" })
    XCTAssertFalse(lib.attempts.contains { $0.label.contains("wav") })
    XCTAssertEqual(lib.activeID, "a")
  }
  func testQueueTargets() async {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let p = Player(Library(root: root), system: false)
    defer { p.shutdown() }
    p.queue = ["a", "b", "c", "d"].map(track)
    p.index = 0
    p.loop = .off
    p.shuffle = false
    p.reorder(1, before: 2)
    XCTAssertEqual(p.queue.map(\.id), ["a", "b", "c", "d"])
    p.reorder(1, before: 3)
    XCTAssertEqual(p.queue.map(\.id), ["a", "c", "b", "d"])
    p.insert([track("x")], before: 2)
    XCTAssertEqual(p.queue.map(\.id), ["a", "c", "x", "b", "d"])
    p.shuffle = true
    let first = p.nextPositions
    p.insert([track("y")], before: first[1])
    XCTAssertEqual(
      p.nextPositions.prefix(3).map { p.queue[$0].id },
      [p.queue[first[0]].id, "y", p.queue[first[1]].id])
  }
}
