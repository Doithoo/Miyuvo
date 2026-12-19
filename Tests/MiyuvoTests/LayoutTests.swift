import XCTest

@testable import Miyuvo

final class LayoutTests: XCTestCase {
  func testWindowSizes() {
    for width: CGFloat in [890, 1000, 1039, 1040, 1180, 1260, 1344, 1728, 2048] {
      let main = width - Layout.sidebar
      let player = min(main - 48, Layout.playerWidth)
      XCTAssertGreaterThanOrEqual(player - 2 * 158 - 2 * 14 - 24, 260)
      let columns = CGFloat(Layout.columns(main))
      let cell = (main - Layout.inset(main) * 2 - 20 * (columns - 1)) / columns
      XCTAssertGreaterThanOrEqual(cell, 140)
    }
  }

  func testToolbarFitsAndCentersSearchInMainPane() {
    for width in stride(from: CGFloat(890), through: 2048, by: 1) {
      let search = width < Layout.compactThreshold ? Layout.compactSearch : Layout.regularSearch
      let left = Layout.toolbarOrigin + Layout.navigationWidth
      let right = width - Layout.toolsWidth - Layout.toolbarTrailing
      let gap = (right - left - search) / 2
      XCTAssertGreaterThanOrEqual(gap, 32)
      XCTAssertEqual(left + gap + search / 2, (width + Layout.sidebar) / 2)
      let start = Layout.navigationStart(width)
      XCTAssertEqual(start, Layout.sidebar + Layout.inset(width - Layout.sidebar))
      XCTAssertLessThanOrEqual(start + 68, left)
    }
  }

  func testPlaylistTopicsWrapIntoBalancedRows() {
    XCTAssertEqual(Layout.topicRows(ShelfSource.wy.topics, width: 1100), [0..<15])
    XCTAssertEqual(Layout.topicRows(ShelfSource.wy.topics, width: 650), [0..<8, 8..<15])
    XCTAssertEqual(Layout.topicRows(ShelfSource.audius.topics, width: 300), [0..<3])
  }

  func testScrollIndicatorAndLastRowClearFloatingPlayer() {
    XCTAssertGreaterThanOrEqual(Layout.indicatorBottom, Layout.playerHeight + Layout.playerBottom)
    XCTAssertGreaterThanOrEqual(Layout.endSpace - Layout.indicatorBottom, 20)
  }
}
