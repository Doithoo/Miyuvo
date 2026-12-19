import XCTest

@testable import Miyuvo

final class UpgradeTests: XCTestCase {
  func testOffsetAndTranslations() {
    let lines = Line.parse("[00:03]风\n[00:03]Breeze\n[00:04]云\n[offset:500]\n[00:nan]invalid")
    XCTAssertEqual(lines.map(\.text), ["风\nBreeze", "云"])
    XCTAssertNil(Line.active(lines, at: 2))
    XCTAssertEqual(Line.active(lines, at: 2.5), 0)
    XCTAssertEqual(Line.active(lines, at: 6), 1)
    XCTAssertNil(Line.active([], at: 4))
  }
}

extension UpgradeTests {
  func testLegacyAndSmartRules() throws {
    let old = Data(#"{"id":"L","name":"L","songs":[]}"#.utf8)
    let list = try JSONDecoder().decode(Playlist.self, from: old)
    XCTAssertNil(list.rule)
    var data = CollectionData()
    var a = Catalog.stations[0]
    a.name = "River"
    a.duration = 301
    let b = Catalog.stations[1]
    data.local = [a, b]
    let smart = Playlist(name: "长曲", rule: SmartRule(pool: .liked, keyword: "river", minimum: 5))
    data.lists = [list, smart]
    XCTAssertTrue(data.tracks(in: smart).isEmpty)
    data.collect([a, a, b], into: nil)
    XCTAssertEqual(data.likes, [a, b])
    XCTAssertEqual(data.tracks(in: smart), [a])
    data.collect([a, b], into: smart.id)
    XCTAssertTrue(data.lists[1].songs.isEmpty)
    data.collect([a, a, b], into: list.id)
    XCTAssertEqual(data.lists[0].songs, [a, b])
    let copy = try JSONDecoder().decode(CollectionData.self, from: JSONEncoder().encode(data))
    XCTAssertEqual(copy.lists, data.lists)
    data.likes = []
    XCTAssertTrue(data.tracks(in: smart).isEmpty)
  }
  func testMovePreservesSelectionOrder() {
    let a = Catalog.stations[0]
    let b = Catalog.stations[1]
    let c = Catalog.stations[2]
    let d = Catalog.stations[3]
    var data = CollectionData()
    data.lists = [Playlist(id: "l", name: "Demo", songs: [a, b, c, d])]
    data.move([a.id, c.id], in: "l", to: d.id, after: true)
    XCTAssertEqual(data.lists[0].songs, [b, d, a, c])
    data.move([a.id, c.id], in: "l", to: b.id, after: false)
    XCTAssertEqual(data.lists[0].songs, [a, c, b, d])
    data.move([a.id, c.id], in: "l", to: a.id, after: true)
    XCTAssertEqual(data.lists[0].songs, [a, c, b, d])
  }
}
