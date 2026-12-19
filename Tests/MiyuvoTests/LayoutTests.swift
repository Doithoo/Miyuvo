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

extension LayoutTests {
  func testListeningFitsTheDetailPane() {
    for width: CGFloat in [890, 1000, 1180, 1344, 1728, 2048] {
      for height: CGFloat in [558, 620, 660, 815, 1030, 1400] {
        let size = CGSize(width: width - Layout.sidebar, height: height)
        for lyrics in [true, false] {
          let layout = ListeningLayout(size, lyrics: lyrics)
          XCTAssertGreaterThanOrEqual(layout.cover, 250)
          XCTAssertLessThanOrEqual(layout.cover, layout.controls)
          XCTAssertLessThanOrEqual(layout.cover + (layout.compact ? 206 : 264), height)
          XCTAssertLessThanOrEqual(layout.gap + layout.controls + layout.lines, size.width)
          XCTAssertLessThan(layout.lineHeight, height)
          if lyrics {
            XCTAssertGreaterThanOrEqual(layout.lines, 280)
          } else {
            XCTAssertEqual(layout.lines + layout.gap, 0)
          }
        }
      }
    }
  }

  @MainActor func testListeningPreservesBrowserHistory() {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let lib = Library(root: root)
    lib.listening = true
    XCTAssertTrue(lib.canGoBack)
    lib.back()
    XCTAssertFalse(lib.listening)
    XCTAssertFalse(lib.canGoBack)
    lib.go(.recent)
    lib.go(.queue)
    lib.back()
    lib.listening = true
    lib.back()
    XCTAssertEqual(lib.page, .recent)
    XCTAssertEqual(lib.past, [.discover])
    XCTAssertEqual(lib.future, [.queue])
    lib.listening = true
    lib.go(.recent)
    XCTAssertFalse(lib.listening)
    lib.listening = true
    lib.go(.likes)
    XCTAssertFalse(lib.listening)
    XCTAssertEqual(lib.past, [.discover, .recent])
  }
}
