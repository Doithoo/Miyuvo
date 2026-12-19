import SwiftUI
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

  func testToolbarCentersSearchAndListeningTitleInMainPane() {
    for width in stride(from: CGFloat(890), through: 2048, by: 1) {
      let search = width < Layout.compactThreshold ? Layout.compactSearch : Layout.regularSearch
      for listening in [false, true] {
        let centerWidth = listening ? Layout.listeningTitleWidth : search
        let left = Layout.toolbarOrigin + Layout.navigationWidth(listening: listening)
        let right = width - Layout.toolsWidth(listening: listening) - Layout.toolbarTrailing
        let gap = (right - left - centerWidth) / 2
        XCTAssertGreaterThanOrEqual(gap, 32)
        XCTAssertEqual(left + gap + centerWidth / 2, (width + Layout.sidebar) / 2)
        let start = Layout.navigationStart(width)
        XCTAssertEqual(start, Layout.sidebar + Layout.inset(width - Layout.sidebar))
        XCTAssertLessThanOrEqual(start + 68, left)
      }
    }
  }

  func testTopicStripKeepsTheSelectedCategoryVisible() {
    for width: CGFloat in [610, 730, 1100, 1800] {
      for source in ShelfSource.allCases {
        let labels = source.topics
        for selected in labels.indices {
          let ids = Layout.visibleTopics(labels, selected: selected, width: width)
          XCTAssertEqual(ids.first, 0)
          XCTAssertTrue(ids.contains(selected))
          XCTAssertEqual(Set(ids).count, ids.count)
          XCTAssertLessThanOrEqual(ids.count, 10)
          let size = ids.reduce(0) { $0 + labels[$1].count * 14 + (width > 800 ? 26 : 20) }
          XCTAssertLessThanOrEqual(CGFloat(size + 106), width)
        }
      }
    }
  }

  func testScrollIndicatorAndLastRowClearFloatingPlayer() {
    XCTAssertGreaterThanOrEqual(Layout.indicatorBottom, Layout.playerHeight + Layout.playerBottom)
    XCTAssertGreaterThanOrEqual(Layout.endSpace - Layout.indicatorBottom, 20)
  }
}

extension LayoutTests {
  @MainActor func testListeningArtworkFadesOnlyAtTheEdges() throws {
    for mask in [ArtworkFeather.cover, ArtworkFeather.wash] {
      let renderer = ImageRenderer(content: mask.frame(width: 256, height: 256))
      let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
      func alpha(_ x: Int, _ y: Int) throws -> CGFloat {
        try XCTUnwrap(bitmap.colorAt(x: x, y: y)).alphaComponent
      }
      for edge in [0, 255] {
        XCTAssertLessThan(try alpha(edge, 128), 0.06)
        XCTAssertLessThan(try alpha(128, edge), 0.06)
      }
      XCTAssertGreaterThan(try alpha(128, 128), 0.99)
      XCTAssertGreaterThan(try alpha(80, 80), 0.99)
      XCTAssertGreaterThan(try alpha(8, 128), 0)
      XCTAssertLessThan(try alpha(8, 128), try alpha(20, 128))
    }
  }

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
