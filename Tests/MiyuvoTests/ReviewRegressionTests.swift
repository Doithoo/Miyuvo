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
  func testScopedSearch() async throws {
    let data = Data(#"{"result":{"artists":[{"id":75,"name":"Music"}]}}"#.utf8)
    XCTAssertEqual(try OnlineScope.parse(data,.artist).entities.first?.title,"Music")
    XCTAssertTrue(LocalMatch.matches("銀河之聲",term:"yhzs"))
    XCTAssertEqual(LocalMatch.expanded("周董"),"周杰伦")
    var cover = track("cover"), original = track("original")
    original.name = "晴天"
    cover.name = original.name; cover.album = "翻唱"
    var hits = SearchHits()
    hits.raw = [cover,original]; hits.rebuild(query:"晴天",preferred:[],preserve:false)
    XCTAssertEqual(hits.songs.first?.id,original.id)
  }
  func testPublicScopeOnline() async throws {
    guard ProcessInfo.processInfo.environment["MIYUVO_ONLINE_TEST"] == "1" else { throw XCTSkip("Online") }
    for scope in [LocalScope.artist,.album,.list,.words] {
      let result = try await OnlineScope.search(scope == .artist ? "周杰伦" : "晴天",scope)
      print("SCOPE",scope,result.entities.count,result.songs.count)
      XCTAssertFalse(result.entities.isEmpty && result.songs.isEmpty,scope.rawValue)
      if scope != .list, let item = result.entities.first {
        let songs = try await item.songs()
        XCTAssertFalse(songs.isEmpty)
      }
    }
  }
  func testWordTimings() async {
    let lines = Line.parse("[1200,300](1200,100,0)你(1300,200,0)好\n[2400,600]<0,300,0>月<300,300,0>亮")
    XCTAssertEqual(lines.map(\.text),["你好","月亮"])
    XCTAssertEqual(lines.flatMap(\.cues).map(\.time),[1.2,1.3,2.4,2.7])
  }
  func testCompilationOrder() async {
    var a = track("a"), b = track("b"), c = track("c")
    a.artist = "A"; b.artist = "B"; c.artist = "C"
    a.albumArtist = "Various"; b.albumArtist = "Various"; c.albumArtist = "Various"
    a.trackNumber = 1; b.trackNumber = 2; c.trackNumber = 1; c.discNumber = 2
    XCTAssertEqual(Song.albumOrder([c,b,a]),[a,b,c])
    XCTAssertTrue(a.precedes(b))
    XCTAssertTrue(b.precedes(c))
    XCTAssertFalse(b.precedes(a))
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
