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
    XCTAssertEqual(lib.downloads.duplicates, [a])
    XCTAssertEqual(lib.downloads.skipped, 0)
    lib.downloads.ask([a, a, b])
    XCTAssertEqual(lib.downloads.pending, [b])
    XCTAssertEqual(lib.downloads.skipped, 1)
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
  func testBufferedStreamHandoff() async throws {
    guard let port = ProcessInfo.processInfo.environment["MIYUVO_STREAM_PORT"], UInt16(port) != nil
    else {
      throw XCTSkip("Loopback server with two 14-second WAV streams")
    }
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let lib = Library(root: root)
    let player = Player(lib, system: false)
    defer {
      player.shutdown()
      try? FileManager.default.removeItem(at: root)
    }
    lib.scripts = [Script(id: "test", name: "test", script: "mock")]
    lib.activeID = "test"
    player.prepareOnline = true
    player.sound.transition = .overlap
    player.sound.seconds = 2
    var calls = [String]()
    player.resolveStream = { request in
      calls.append(request.song.id)
      let url = URL(string: "http://127.0.0.1:\(port)/\(request.song.id).wav")!
      return Resolution.Stream(url: url, route: "fixture")
    }
    let songs = ["first", "second"].map { id in
      var song = track(id)
      song.album = id
      song.source = "kw"
      song.duration = 14
      return song
    }
    player.play(songs)
    for _ in 0..<400 {
      if player.current == songs[1] && !player.waiting { break }
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertEqual(calls, ["first", "second"])
    XCTAssertEqual(player.current, songs[1])
    XCTAssertFalse(player.waiting)
    XCTAssertGreaterThan(player.preciseTime, 1)
    XCTAssertLessThan(player.preciseTime, 3)
  }
  func testScopedSearch() async throws {
    let data = Data(#"{"result":{"artists":[{"id":75,"name":"Music"}]}}"#.utf8)
    XCTAssertEqual(try OnlineScope.parse(data, .artist).entities.first?.title, "Music")
    XCTAssertTrue(LocalMatch.matches("銀河之聲", term: "yhzs"))
    XCTAssertEqual(LocalMatch.expanded("周董"), "周杰伦")
    var cover = track("cover")
    var original = track("original")
    original.name = "晴天"
    cover.name = original.name
    cover.album = "翻唱"
    var hits = SearchHits()
    hits.raw = [cover, original]
    hits.rebuild(query: "晴天", preferred: [], preserve: false)
    XCTAssertEqual(hits.songs.first?.id, original.id)
  }
  func testPublicScopeOnline() async throws {
    guard ProcessInfo.processInfo.environment["MIYUVO_ONLINE_TEST"] == "1" else {
      throw XCTSkip("Online")
    }
    for scope in [LocalScope.artist, .album, .list, .words] {
      let result = try await OnlineScope.search(scope == .artist ? "周杰伦" : "晴天", scope)
      print("SCOPE", scope, result.entities.count, result.songs.count)
      XCTAssertFalse(result.entities.isEmpty && result.songs.isEmpty, scope.rawValue)
      if scope != .list, let item = result.entities.first {
        let songs = try await item.songs()
        XCTAssertFalse(songs.isEmpty)
      }
    }
  }
  func testWordTimings() async {
    let lines = Line.parse("[1200,300](1200,100,0)你(1300,200,0)好\n[2400,600]<0,300,0>月<300,300,0>亮")
    XCTAssertEqual(lines.map(\.text), ["你好", "月亮"])
    XCTAssertEqual(lines.flatMap(\.cues).map(\.time), [1.2, 1.3, 2.4, 2.7])
  }
  func testCompilationOrder() async {
    var a = track("a")
    var b = track("b")
    var c = track("c")
    a.artist = "A"
    b.artist = "B"
    c.artist = "C"
    a.albumArtist = "Various"
    b.albumArtist = "Various"
    c.albumArtist = "Various"
    a.trackNumber = 1
    b.trackNumber = 2
    c.trackNumber = 1
    c.discNumber = 2
    XCTAssertEqual(Song.albumOrder([c, b, a]), [a, b, c])
    XCTAssertTrue(a.precedes(b))
    XCTAssertTrue(b.precedes(c))
    XCTAssertFalse(b.precedes(a))
  }
  func testUndoPreservesPlayback() async {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let lib = Library(root: dir)
    defer {
      lib.flush()
      try? FileManager.default.removeItem(at: dir)
    }
    let song = track("x")
    lib.data.likes = [song]
    lib.data.local = [song]
    lib.record(song)
    lib.restoreLists()
    XCTAssertTrue(lib.data.local.isEmpty)
    lib.restoreLists()
    XCTAssertTrue(lib.data.likes.isEmpty)
    XCTAssertEqual(lib.data.recent, [song])
    lib.restoreLists(redo: true)
    XCTAssertEqual(lib.data.likes, [song])
    XCTAssertEqual(lib.data.plays(song), 1)
  }
  func testMP3AndFinder() async throws {
    guard let input = ProcessInfo.processInfo.environment["MIYUVO_MP3"] else {
      throw XCTSkip("Local MP3 fixture")
    }
    let source = URL(fileURLWithPath: input)
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let lib = Library(root: dir)
    let player = Player(lib, system: false)
    defer {
      player.shutdown()
      try? FileManager.default.removeItem(at: dir)
    }
    let bytes = try Data(contentsOf: source)
    var song = track("copy")
    song.duration = 6
    song.trackNumber = 7
    let copy = dir.appending(path: "test.mp3")
    try await TaggedAudio.write(song, from: source, to: copy)
    XCTAssertEqual(try Data(contentsOf: source), bytes)
    lib.openFile(source, player: player)
    lib.openFile(copy, player: player)
    for _ in 0..<40 where player.queue.count != 2 { try await Task.sleep(for: .milliseconds(80)) }
    XCTAssertTrue(player.playing)
    XCTAssertEqual(player.queue.count, 2)
    XCTAssertEqual(player.queue.last?.name, song.name)
    XCTAssertEqual(player.queue.last?.trackNumber, 7)
  }
  func testTransferResume() async throws {
    guard let port = ProcessInfo.processInfo.environment["MIYUVO_RANGE_PORT"], Int(port) != nil
    else { throw XCTSkip("Loopback range server") }
    let url = URL(string: "http://127.0.0.1:" + port + "/track")!
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let first = ResumeTransfer(folder: root, id: "fixture")
    let session = URLSession(configuration: .ephemeral)
    let task = Task {
      try await first.fetch(
        session: session, url: url, quality: "128k", allowResume: true,
        sourceID: "a")
    }
    try await Task.sleep(for: .milliseconds(460))
    first.stop(discard: false)
    _ = try? await task.value
    for _ in 0..<20 where !FileManager.default.fileExists(atPath: first.file.path) {
      try await Task.sleep(for: .milliseconds(60))
    }
    XCTAssertTrue(FileManager.default.fileExists(atPath: first.file.path))
    // A different source must neither consume nor overwrite the partial download.
    let other = ResumeTransfer(folder: root, id: "fixture")
    let (fresh, initial) = try await other.fetch(
      session: session, url: url, quality: "128k", allowResume: true,
      sourceID: "b")
    defer { try? FileManager.default.removeItem(at: fresh) }
    XCTAssertEqual((initial as? HTTPURLResponse)?.statusCode, 200)
    XCTAssertFalse(other.usedResume)
    XCTAssertTrue(FileManager.default.fileExists(atPath: first.file.path))
    let second = ResumeTransfer(folder: root, id: "fixture")
    let (file, response) = try await second.fetch(
      session: session, url: url, quality: "128k", allowResume: true,
      sourceID: "a")
    defer { try? FileManager.default.removeItem(at: file) }
    XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 206)
    XCTAssertEqual(try Data(contentsOf: file).count, 8_388_608)
  }
  func testLocalMoodAndAvailability() async {
    var data = CollectionData()
    var song = track("piano")
    song.genre = "Classical"
    let others = (0..<80).map { track(String($0)) }
    data.likes = others + [song]
    let result = data.selected(.mood, downloads: [], scene: Mix.scenes[2])
    XCTAssertEqual(result.first, song)
    XCTAssertEqual(data.selected(.daily, downloads: [], available: [song.id]), [song])
    XCTAssertTrue(data.selected(.rediscover, downloads: []).isEmpty)
    XCTAssertEqual(data.selected(.new, downloads: []).count, 81)
  }
  func testCancelDoesNotStartFallback() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let library = Library(root: root)
    let player = Player(library, system: false)
    defer {
      player.shutdown()
      try? FileManager.default.removeItem(at: root)
    }
    library.scripts = ["a", "b"].map { Script(id: $0, name: $0, script: "mock") }
    library.activeID = "a"
    library.fallbackIDs = ["b"]
    var calls = [String]()
    player.resolveStream = { request in
      calls.append(request.source.id)
      try await Task.sleep(for: .seconds(2))
      throw Problem("failed")
    }
    player.play([track("cancel")])
    try await Task.sleep(for: .milliseconds(100))
    player.toggle()
    try await Task.sleep(for: .milliseconds(100))
    XCTAssertFalse(player.playing)
    XCTAssertEqual(calls, ["a"])
    XCTAssertNil(player.failure)
  }
  func testDiscoveryRestore() async throws {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let first = Discovery()
    first.configure(defaults)
    first.selectTopic(1)
    first.sortByPlays = true
    first.chartFilter = "pop"
    first.select(.tx)
    first.chartFilter = "new"
    let next = Discovery()
    next.configure(defaults)
    XCTAssertEqual(next.topic, 1)
    XCTAssertTrue(next.sortByPlays)
    XCTAssertEqual(next.chartFilter, "pop")
    next.select(.tx)
    XCTAssertEqual(next.chartFilter, "new")
  }
  func testScanLargeLibrary() async throws {
    guard ProcessInfo.processInfo.environment["MIYUVO_SCAN_BENCH"] == "1" else {
      throw XCTSkip("Optional metadata scan")
    }
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let file = root.appending(path: "0.wav")
    do {
      let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
      let audio = try AVAudioFile(forWriting: file, settings: format.settings)
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2048)!
      buffer.frameLength = 2048
      buffer.floatChannelData![0].initialize(repeating: 0, count: 2048)
      try audio.write(from: buffer)
    }
    for i in 1..<10000 { try fm.linkItem(at: file, to: root.appending(path: String(i) + ".wav")) }
    let start = Date()
    let rows = await LocalFiles.scan([root])
    XCTAssertEqual(rows.count, 10000)
    print("BENCH scan10000", Date().timeIntervalSince(start))
  }
  func testMembershipInvalidation() async {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let lib = Library(root: dir)
    defer {
      lib.flush()
      try? FileManager.default.removeItem(at: dir)
    }
    let smart = Playlist(name: "Favorites", rule: SmartRule(pool: .liked))
    let song = track("item")
    lib.data.lists = [smart]
    XCTAssertFalse(lib.contains(song, in: smart))
    lib.like(song)
    XCTAssertTrue(lib.contains(song, in: smart))
    lib.restoreLists()
    XCTAssertFalse(lib.contains(song, in: smart))
    XCTAssertFalse(lib.liked(song))
  }
  func testUpgradeRoundTrip() throws {
    guard let path = ProcessInfo.processInfo.environment["MIYUVO_MIGRATION_FILE"] else {
      throw XCTSkip("Optional local migration")
    }
    let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
    let original = try JSONDecoder().decode(CollectionData.self, from: bytes)
    let copy = try JSONDecoder().decode(CollectionData.self, from: JSONEncoder().encode(original))
    XCTAssertTrue(
      copy.lists == original.lists && copy.likes == original.likes && copy.local == original.local
        && copy.recent == original.recent && copy.playCounts == original.playCounts)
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
