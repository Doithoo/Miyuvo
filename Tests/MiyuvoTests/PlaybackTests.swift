import XCTest

@testable import Miyuvo

final class PlaybackTests: XCTestCase {
  func testScriptHeader() {
    let script = Script(
      id: "a", name: "file",
      script: "/**\n * @name Demo\n * @version 1.3\n * @rawScript fail\n */\n")
    let fields = script.scriptInfo(script.script)
    XCTAssertEqual(fields["name"], "Demo")
    XCTAssertEqual(fields["version"], "1.3")
    XCTAssertEqual(fields["rawScript"], script.script)
  }
  func testResolverProcess() async throws {
    let fixture = Script(
      id: "test", name: "fixture",
      script: """
        /**
         * @version 2
         */
        lx.on('request', async ({info}) => 'https://example.org/' + lx.currentScriptInfo.version + '/' + info.musicInfo.songmid + '/' + info.type);
        lx.send('inited',{sources:{kw:{qualitys:['128k'],actions:['musicUrl']}}});
        """)
    let song = LX.song(
      source: "kw", name: "Song", artist: "Artist", duration: 90, meta: ["songId": "123"])
    let url = try await Resolution(source: fixture, song: song, quality: "320k").resolve()
    XCTAssertEqual(url.absoluteString, "https://example.org/2/123/128k")
  }

  func testMatching() {
    let original = LX.song(
      source: "wy", name: "星光", artist: "Demo", duration: 180, meta: ["songId": "1"])
    var other = original
    other.source = "kw"
    other.artist = "demo"
    other.duration = 181
    var wrong = other
    wrong.duration = 190
    XCTAssertEqual(Resolution.equivalent(original, in: [wrong, other]), other)
    XCTAssertNil(Resolution.equivalent(original, in: [wrong]))
    wrong.duration = 180
    wrong.name = "星光 (Live)"
    XCTAssertNil(Resolution.equivalent(original, in: [wrong]))
    wrong.name = "星光"
    wrong.artist = "Cover"
    XCTAssertNil(Resolution.equivalent(original, in: [wrong]))
  }
  func testInstrumentalPlaceholdersDoNotHideRealLyrics() {
    func show(_ text: String) -> Bool { Line.hasLyrics(Line.parse(text)) }
    XCTAssertFalse(show(""))
    XCTAssertFalse(show("[00:00]作曲: dylanf\n[00:03]编曲：dylanf\n[00:12]纯音乐，请欣赏"))
    XCTAssertFalse(show("[00:01]純音樂，請欣賞。"))
    XCTAssertFalse(show("[00:00]Instrumental"))
    XCTAssertTrue(show("[00:01]纯音乐，请欣赏\n[00:01]Real translated line"))
    XCTAssertTrue(show("[00:00]作曲: Miyuvo\n[00:03]纯音乐的夜晚"))
    XCTAssertTrue(show("[00:00]作曲：Miyuvo"))
  }

  @MainActor func testImportedSourceWorksAfterOriginalIsRemoved() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let lib = Library(root: dir)
    let file = dir.appending(path: "Demo.js")
    let fixture = """
      lx.on('request', async ({action,info}) => {
        if (action === 'lyric') return {lyric:'[00:02]Morning', tlyric:'[00:02]清晨'};
        return 'https://example.org/' + info.musicInfo.songmid;
      });
      lx.send('inited',{sources:{kw:{qualitys:['128k'],actions:['musicUrl','lyric']}}});
      """
    try fixture.write(to: file, atomically: true, encoding: .utf8)
    XCTAssertEqual(try lib.importSources(from: file), 1)
    try FileManager.default.removeItem(at: file)
    let source = try XCTUnwrap(Library(root: dir).scripts.first)
    let song = LX.song(
      source: "kw", name: "Test", artist: "Artist", duration: 90, meta: ["songId": 123])
    let stream = try await Resolution(source: source, song: song, quality: "128k").stream()
    XCTAssertEqual(stream.url.absoluteString, "https://example.org/123")
    let provider = try XCTUnwrap(stream.lyricProvider)
    let words = try await provider.lyrics()
    XCTAssertEqual(Line.parse(words ?? "").first?.translation, "清晨")
    var options = DownloadOptions()
    options.artwork = false
    options.lyrics = true
    let files = await Downloads.sidecars(
      song, options: options, session: .shared, provider: provider)
    XCTAssertEqual(files.first?.0, "lrc")
    XCTAssertEqual(files.first?.1, Data((words ?? "").utf8))
  }

  @MainActor func testMissingSourceAsksForSetup() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let lib = Library(root: dir)
    let player = Player(lib, system: false)
    defer { player.shutdown() }
    player.play([
      LX.song(source: "kw", name: "Test", artist: "Artist", duration: 90, meta: ["songId": 123])
    ])
    for _ in 0..<20 where !lib.showSources { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertTrue(lib.showSources)
    XCTAssertFalse(player.playing)
    XCTAssertTrue(player.route.isEmpty)
  }

  @MainActor func testQueue() {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let lib = Library(root: dir)
    let p = Player(lib, system: false)
    defer { p.shutdown() }
    p.queue = Array(Catalog.stations.prefix(3))
    p.index = 1
    p.remove(at: 0)
    XCTAssertEqual(p.current, Catalog.stations[1])
    p.remove(at: 0)
    XCTAssertEqual(p.current, Catalog.stations[2])
    p.remove(at: 0)
    XCTAssertNil(p.current)
    XCTAssertTrue(p.queue.isEmpty)
  }
  @MainActor func testMigration() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let old = dir.appending(path: "original")
    let new = dir.appending(path: "new")
    let lib = Library(root: old)
    lib.like(Catalog.stations[1])
    lib.flush()
    try Library.migrate(from: old, to: new)
    let migrated = Library(root: new)
    XCTAssertEqual(migrated.data.likes, lib.data.likes)
    migrated.like(Catalog.stations[2])
    migrated.flush()
    try Library.migrate(from: old, to: new)
    XCTAssertEqual(Library(root: new).data.likes.count, 2)
    XCTAssertEqual(Library(root: old).data.likes.count, 1)
  }
}
