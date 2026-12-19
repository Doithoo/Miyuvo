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
  func testCache() {
    func le(_ n: UInt64) -> Data { withUnsafeBytes(of: n.littleEndian) { Data($0) } }
    let key = Data("1/0/fixture".utf8)
    var header = le(0xfcfb_6d1b_a772_5c30)
    header += Data(repeating: 0, count: 4)
    header += le(UInt64(key.count))
    header += Data(repeating: 0, count: 4)
    header += key
    func block(_ start: UInt64, _ content: String) -> Data {
      le(0xeb97_bf01_6553_676b) + le(start) + le(UInt64(content.utf8.count)) + le(0)
        + Data(content.utf8)
    }
    let data = header + block(3, "abcd") + block(0, "ID3")
    XCTAssertEqual(LXMedia.extract(data, key: key, duration: 0), Data("ID3abcd".utf8))
    XCTAssertNil(LXMedia.extract(data.dropLast(), key: key, duration: 0))
    XCTAssertNil(LXMedia.extract(data, key: key, duration: 140))
    XCTAssertNil(
      LXMedia.extract(header + block(4, "abcd") + block(0, "ID3"), key: key, duration: 0))
    XCTAssertNil(LXMedia.extract(header + block(UInt64.max, "abcd"), key: key, duration: 0))
    XCTAssertNil(LXMedia.extract(data, key: Data("9/0/fixture".utf8), duration: 0))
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
