import AppKit
import Observation
import XCTest

@testable import Miyuvo

final class PlaybackEfficiencyTests: XCTestCase {
  func testThumbnailSizeAndCrop() throws {
    XCTAssertEqual(Cover.pixels(for: 40, scale: 2), 96)
    XCTAssertEqual(Cover.pixels(for: 90, scale: 2), 192)
    XCTAssertEqual(Cover.pixels(for: 140, scale: 2), 384)
    XCTAssertEqual(Cover.pixels(for: 590, scale: 2), 640)
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")
    for name in ["moon", "sunset"] {
      let source = try XCTUnwrap(
        CGImageSourceCreateWithURL(root.appending(path: name + ".jpg") as CFURL, nil))
      let small = try XCTUnwrap(Cover.thumbnail(source, pixels: 96))
      let large = try XCTUnwrap(Cover.thumbnail(source))
      XCTAssertEqual(min(small.width, small.height), 96, accuracy: 1)
      XCTAssertLessThan(small.bytesPerRow * small.height, large.bytesPerRow * large.height)
      XCTAssertLessThanOrEqual(max(large.width, large.height), 640)
    }
  }

  @MainActor func testDistinctCoverSizesAndReuse() async throws {
    let small = await Cover.load("moon", pixels: 96)
    let large = await Cover.load("moon", pixels: 384)
    let another = await Cover.load("moon", pixels: 96)
    XCTAssertEqual(try XCTUnwrap(small).size.width, 96)
    XCTAssertEqual(try XCTUnwrap(large).size.width, 384)
    XCTAssertTrue(small === another)
  }

  @MainActor func testLyricObservationOnlyChangesAtBoundaries() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let player = Player(Library(root: folder), system: false)
    defer { player.shutdown() }
    player.queue = Array(Catalog.stations.prefix(2))
    player.lyrics = Line.parse("[00:01]Day\n[00:02]Night")
    player.progress.elapsed = 1.1
    let changed = expectation(description: "The clock stays within a single line")
    changed.isInverted = true
    withObservationTracking {
      XCTAssertEqual(player.activeLine, 0)
    } onChange: {
      changed.fulfill()
    }
    for i in 12...19 { player.progress.elapsed = Double(i) / 10 }
    await fulfillment(of: [changed], timeout: 0.03)
    player.progress.elapsed = 2
    XCTAssertEqual(player.activeLine, 1)
    player.delay = 0.3
    XCTAssertEqual(player.activeLine, 0)
    player.index = 1
    XCTAssertEqual(player.activeLine, 1)
    player.lyrics = []
    XCTAssertNil(player.activeLine)
  }
}
