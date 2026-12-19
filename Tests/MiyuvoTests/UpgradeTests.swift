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
