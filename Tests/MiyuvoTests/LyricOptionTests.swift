import XCTest

@testable import Miyuvo

final class LyricOptionTests: XCTestCase {
  func testCalibrationLabelsAndBounds() {
    var options = LyricOptions()
    let key = "track"
    XCTAssertEqual(LyricOptions.timingLabel(options[key]), "0.0 秒")
    options[key] -= 0.1
    XCTAssertEqual(LyricOptions.timingLabel(options[key]), "提前 0.1 秒")
    options[key] += 0.2
    XCTAssertEqual(LyricOptions.timingLabel(options[key]), "延后 0.1 秒")
    options[key] = 31
    XCTAssertEqual(options[key], 30)
    options[key] = 0
    XCTAssertEqual(options, LyricOptions())
  }

  @MainActor func testTiming() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let p = Player(Library(root: root), system: false)
    defer { p.shutdown() }
    p.queue = Array(Catalog.stations.prefix(2))
    p.lyrics = Line.parse("[00:01]Day\n[00:01]日\n[00:02]Night")
    XCTAssertEqual(p.lyrics.first?.original, "Day")
    XCTAssertEqual(p.lyrics.first?.translation, "日")
    p.progress.elapsed = 1.1
    p.delay = 0.2
    XCTAssertNil(p.activeLine)
    p.index = 1
    XCTAssertEqual(p.activeLine, 0)
    p.delay = -99
    XCTAssertEqual(p.delay, -30)
    p.index = 0
    XCTAssertEqual(p.delay, 0.2)
    XCTAssertEqual(
      try JSONDecoder().decode(LyricOptions.self, from: JSONEncoder().encode(p.words)), p.words)
  }
}
