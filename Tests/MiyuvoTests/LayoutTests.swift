import SwiftUI
import XCTest

@testable import Miyuvo

final class LayoutTests: XCTestCase {
  @MainActor func testSidebarRevealsOnlyTheGroupOfANewlyCreatedPlaylist() throws {
    _ = NSApplication.shared
    let suite = "SidebarTests." + UUID().uuidString
    let store = try XCTUnwrap(UserDefaults(suiteName: suite))
    store.set(false, forKey: "sidebarLibraryExpanded")
    store.set(false, forKey: "sidebarPlaylistsExpanded")
    let root = FileManager.default.temporaryDirectory.appending(path: suite)
    let library = Library(root: root)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 208, height: 640),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer {
      window.close()
      store.removePersistentDomain(forName: suite)
      library.flush()
      try? FileManager.default.removeItem(at: root)
    }
    let sidebar = NSHostingView(
      rootView: Sidebar(sidebarWidth: 208).environment(library).defaultAppStorage(store))
    window.contentView = sidebar
    sidebar.layoutSubtreeIfNeeded()
    library.go(.recent)
    library.beginPlaylist()
    sidebar.layoutSubtreeIfNeeded()
    XCTAssertFalse(store.bool(forKey: "sidebarPlaylistsExpanded"))
    library.create("新歌单")
    sidebar.layoutSubtreeIfNeeded()
    XCTAssertTrue(store.bool(forKey: "sidebarPlaylistsExpanded"))
    XCTAssertFalse(store.bool(forKey: "sidebarLibraryExpanded"))
    XCTAssertEqual(library.page, .list(try XCTUnwrap(library.data.lists.last?.id)))
    library.back()
    XCTAssertEqual(library.page, .recent)
  }

  @MainActor func testRoundToolbarTargetIncludesGlassRimButNotCorners() {
    let button = Glyph("chevron.down", "收起正在播放", 14, diameter: 34, shortcut: "Esc") {}
    let side = button.diameter
    let circle = Circle().path(in: CGRect(x: 0, y: 0, width: side, height: side))
    let contains = ControlTracking<Circle>.contains
    XCTAssertTrue(contains(.active(CGPoint(x: 17, y: 17)), circle))
    XCTAssertTrue(contains(.active(CGPoint(x: 33, y: 17)), circle))
    for x in [2, 32] {
      for y in [2, 32] {
        XCTAssertFalse(contains(.active(CGPoint(x: x, y: y)), circle))
      }
    }
    XCTAssertFalse(contains(.ended, circle))
    let regular = Glyph("chevron.left", "返回", 14) {}
    XCTAssertEqual(regular.diameter, 28)
  }

  @MainActor func testCapsuleTracksFlatEdgesAndRoundedEnds() {
    let capsule = Capsule().path(in: CGRect(x: 0, y: 0, width: 100, height: 34))
    let contains = ControlTracking<Capsule>.contains
    XCTAssertTrue(contains(.active(CGPoint(x: 50, y: 1)), capsule))
    XCTAssertTrue(contains(.active(CGPoint(x: 99, y: 17)), capsule))
    XCTAssertFalse(contains(.active(CGPoint(x: 98, y: 2)), capsule))
    XCTAssertFalse(contains(.ended, capsule))
  }

  @MainActor func testDisabledControlsNeverHighlightAndPressTakesPriority() {
    let opacity = ControlHover<Circle>.opacity
    for increased in [false, true] {
      XCTAssertEqual(opacity(false, true, true, increased), 0)
      XCTAssertEqual(opacity(false, true, false, increased), 0)
      XCTAssertEqual(opacity(true, false, false, increased), 0)
      XCTAssertGreaterThan(opacity(true, true, false, increased), 0)
      XCTAssertGreaterThan(opacity(true, true, true, increased), opacity(true, true, false, increased))
    }
    XCTAssertGreaterThan(opacity(true, true, false, true), opacity(true, true, false, false))
  }

  @MainActor func testJournalSeparatesBookmarksAndKeepsMonthFreeOfOverlays() throws {
    let moment = Moment(song: Catalog.stations[0], time: 30)
    let lyric = Moment(song: moment.song, time: 30, text: "一句歌词")
    XCTAssertNil(JournalTab.month.emptyState)
    XCTAssertEqual(JournalTab.moments.items(in: [lyric, moment]).map(\.id), [moment.id])
    XCTAssertEqual(JournalTab.lyrics.items(in: [lyric, moment]).map(\.id), [lyric.id])
    XCTAssertTrue(JournalTab.moments.items(in: [lyric]).isEmpty)
    XCTAssertTrue(JournalTab.lyrics.items(in: [moment]).isEmpty)
    let moments = try XCTUnwrap(JournalTab.moments.emptyState)
    let lyrics = try XCTUnwrap(JournalTab.lyrics.emptyState)
    XCTAssertEqual(moments.symbol, "bookmark")
    XCTAssertTrue(moments.hint.contains("⌘B"))
    XCTAssertEqual(lyrics.symbol, Design.lyricsSymbol)
    XCTAssertTrue(lyrics.hint.contains("收藏这句歌词"))
  }

  func testListeningCalendarRespectsFirstWeekdayAndMonthBoundaries() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
    calendar.firstWeekday = 2
    let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 1)))
    let next = try XCTUnwrap(calendar.date(byAdding: .month, value: 1, to: start))
    let a = Catalog.stations[0]
    let b = Catalog.stations[1]
    let events = [
      Listen(date: start.addingTimeInterval(-1), song: b),
      Listen(date: start, song: a),
      Listen(date: start.addingTimeInterval(60), song: a),
      Listen(date: next.addingTimeInterval(-1), song: b),
      Listen(date: next, song: b),
    ]
    let march = ListeningMonth(date: start, all: events, calendar: calendar)
    XCTAssertEqual(march.weekdays.first, calendar.veryShortStandaloneWeekdaySymbols[1])
    XCTAssertEqual(march.leading, 6)
    XCTAssertEqual(march.weeks, 6)
    XCTAssertEqual(march.count, 31)
    XCTAssertEqual(march.events.count, 3)
    XCTAssertEqual(march.days[1]?.count, 2)
    XCTAssertEqual(march.days[31]?.count, 1)
    XCTAssertEqual(march.uniqueSongs, 2)
    XCTAssertEqual(march.top, a)
    calendar.firstWeekday = 1
    XCTAssertEqual(ListeningMonth(date: start, all: events, calendar: calendar).weeks, 5)
    let february = ListeningMonth(date: start.addingTimeInterval(-1), all: [], calendar: calendar)
    XCTAssertEqual(february.weeks, 4)
    XCTAssertEqual(february.uniqueSongs, 0)
  }

  @MainActor func testMonthlyCardAppearanceAndExport() throws {
    let date = Date(timeIntervalSince1970: 1_750_000_000)
    var a = Catalog.stations[0]
    a.artist = "海岸"
    a.name = "风与月"
    var b = Catalog.stations[1]
    b.artist = "林溪"
    b.name = "明天见"
    let stats = ListeningMonth(
      date: date,
      all: [
        Listen(date: date, song: b), Listen(date: date.addingTimeInterval(-5), song: a),
      ])
    XCTAssertEqual(stats.topArtist, b.artist)
    XCTAssertEqual(stats.top, b)
    var long = a
    long.name = String(repeating: "Very long song title ", count: 10)
    long.artist = String(repeating: "艺人", count: 30)
    let crowded = ListeningMonth(
      date: date, all: Array(repeating: Listen(date: date, song: long), count: 10_000))
    let empty = ListeningMonth(date: date, all: [])
    for scheme in [ColorScheme.light, .dark] {
      let image = try XCTUnwrap(MonthlyCard.render(stats, scheme: scheme))
      let bitmap = NSBitmapImageRep(cgImage: image)
      XCTAssertEqual(image.width, 1200)
      for month in [crowded, empty] {
        let other = try XCTUnwrap(MonthlyCard.render(month, scheme: scheme))
        XCTAssertEqual(other.width, image.width)
        XCTAssertEqual(other.height, image.height)
      }
      let background = try XCTUnwrap(bitmap.colorAt(x: 60, y: 17)?.usingColorSpace(.deviceRGB))
      XCTAssertGreaterThan(background.alphaComponent, 0.99)
      if scheme == .light {
        XCTAssertGreaterThan(background.redComponent, 0.9)
      } else {
        XCTAssertLessThan(background.redComponent, 0.35)
      }
      if let output = ProcessInfo.processInfo.environment["MIYUVO_CARD_PREVIEW"] {
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(
          to: URL(fileURLWithPath: output + (scheme == .light ? "light" : "dark") + ".png"))
      }
    }
  }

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
  @MainActor func testVinylIsCircularWithATransparentSurround() throws {
    for edge in [184, 200, 295, 356, 412] {
      let side = CGFloat(edge)
      let renderer = ImageRenderer(content: RecordSurface().frame(width: side, height: side))
      let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
      func alpha(_ x: Int, _ y: Int) throws -> CGFloat {
        try XCTUnwrap(bitmap.colorAt(x: x, y: y)).alphaComponent
      }
      for corner in [0, edge - 1] {
        for other in [0, edge - 1] {
          XCTAssertEqual(try alpha(corner, other), 0)
        }
      }
      for inside in [4, edge / 2, edge - 5] {
        XCTAssertGreaterThan(try alpha(inside, edge / 2), 0.99)
        XCTAssertGreaterThan(try alpha(edge / 2, inside), 0.99)
      }
    }
  }

  func testVinylAndSpectrumFitAboveTheTrackControls() {
    for width in [682, 952, 1152, 1472, 1920] {
      for height in [558, 659, 660, 848, 1350] {
        for lyrics in [true, false] {
          let layout = ListeningLayout(CGSize(width: width, height: height), lyrics: lyrics)
          let vinyl = VinylLayout(layout)
          XCTAssertLessThan(vinyl.diameter, layout.cover)
          // Even at the minimum window width the paper label is at least 83 pt.
          XCTAssertGreaterThanOrEqual(vinyl.diameter / 2, 83)
          XCTAssertLessThanOrEqual(vinyl.diameter, 316)
          XCTAssertGreaterThanOrEqual(vinyl.top, -8)
          let center = vinyl.top + vinyl.diameter / 2
          XCTAssertLessThan(center, layout.cover * 0.31)
          XCTAssertGreaterThan(vinyl.soloOffset, 0)
          XCTAssertEqual(center + vinyl.soloOffset, layout.cover * 0.40, accuracy: 1)
          XCTAssertLessThan(vinyl.top + vinyl.soloOffset + vinyl.diameter, layout.cover)
          XCTAssertGreaterThanOrEqual(vinyl.gap, 10)
          XCTAssertGreaterThanOrEqual(vinyl.spectrum.width, vinyl.diameter)
          XCTAssertLessThanOrEqual(vinyl.spectrum.width, layout.controls)
          XCTAssertGreaterThanOrEqual(vinyl.spectrum.height, 50)
          XCTAssertLessThan(
            vinyl.top + vinyl.diameter + vinyl.gap + vinyl.spectrum.height, vinyl.height)
          XCTAssertEqual(vinyl.height, layout.cover + layout.artworkPadding)
        }
      }
    }
  }

  @MainActor func testLyricFollowWaitsForLastWheelTickEvenWithPointerAtEdge() async throws {
    let activity = LyricScrollActivity(idleDelay: .milliseconds(400))
    activity.setReturnAllowed(true)
    activity.setHovering(true)
    XCTAssertFalse(activity.browsing)
    activity.scrolled()
    try await Task.sleep(for: .milliseconds(260))
    activity.scrolled()
    try await Task.sleep(for: .milliseconds(240))
    XCTAssertTrue(activity.browsing)
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertFalse(activity.browsing)
    XCTAssertTrue(activity.hovering)
  }

  @MainActor func testLyricFollowWaitsForGestureAndKnobRelease() async throws {
    let activity = LyricScrollActivity(idleDelay: .milliseconds(200))
    activity.setReturnAllowed(true)
    activity.setTracking(true)
    activity.scrolled()
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertTrue(activity.browsing)
    activity.setDragging(true)
    activity.setTracking(false)
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertTrue(activity.browsing)
    activity.setDragging(false)
    XCTAssertTrue(activity.browsing)
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertFalse(activity.browsing)
  }

  @MainActor func testLyricFollowRestartsAfterPauseOrSelection() async throws {
    let activity = LyricScrollActivity(idleDelay: .milliseconds(300))
    activity.setReturnAllowed(true)
    activity.scrolled()
    activity.setReturnAllowed(false)
    try await Task.sleep(for: .milliseconds(420))
    XCTAssertTrue(activity.browsing)
    activity.setReturnAllowed(true)
    try await Task.sleep(for: .milliseconds(120))
    XCTAssertTrue(activity.browsing)
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertFalse(activity.browsing)
  }

  @MainActor func testLyricManualReturnAndResetCancelOldDeadlines() async throws {
    let activity = LyricScrollActivity(idleDelay: .milliseconds(400))
    activity.setReturnAllowed(true)
    activity.scrolled()
    try await Task.sleep(for: .milliseconds(260))
    activity.returnToCurrent()
    XCTAssertFalse(activity.browsing)
    activity.scrolled()
    try await Task.sleep(for: .milliseconds(240))
    XCTAssertTrue(activity.browsing)
    activity.reset()
    XCTAssertFalse(activity.browsing)
    XCTAssertFalse(activity.visible)
  }

  @MainActor func testLyricIndicatorFollowsManualInputOnly() async throws {
    let activity = LyricScrollActivity()
    let bar = LyricScroller(frame: NSRect(x: 0, y: 0, width: 15, height: 500))
    bar.activity = activity
    bar.doubleValue = 0.65
    XCTAssertFalse(activity.browsing)
    XCTAssertFalse(activity.visible)
    XCTAssertNil(bar.hitTest(NSPoint(x: 7, y: 250)))
    activity.scrolled()
    XCTAssertTrue(activity.visible)
    try await Task.sleep(for: .milliseconds(450))
    activity.scrolled()
    try await Task.sleep(for: .milliseconds(650))
    XCTAssertTrue(activity.visible)
    try await Task.sleep(for: .milliseconds(500))
    XCTAssertFalse(activity.visible)
    XCTAssertEqual(bar.doubleValue, 0.65, accuracy: 0.001)
  }

  @MainActor func testLyricIndicatorStaysVisibleWhileDraggingAndResetsOnReturn() async throws {
    let activity = LyricScrollActivity()
    activity.scrolled()
    activity.setDragging(true)
    try await Task.sleep(for: .milliseconds(1100))
    XCTAssertTrue(activity.visible)
    activity.setDragging(false)
    XCTAssertTrue(activity.visible)
    activity.reset()
    XCTAssertFalse(activity.visible)
    activity.scrolled()
    XCTAssertTrue(activity.visible)
    try await Task.sleep(for: .milliseconds(1100))
    XCTAssertFalse(activity.visible)
  }

  @MainActor func testLyricEdgeAllowsDirectDragAndKeepsIndicatorAvailable() async throws {
    let activity = LyricScrollActivity()
    let bar = LyricScroller(frame: NSRect(x: 0, y: 0, width: 15, height: 500))
    bar.activity = activity
    activity.setHovering(true)
    XCTAssertTrue(activity.visible)
    XCTAssertFalse(activity.scrolling)
    XCTAssertNotNil(bar.hitTest(NSPoint(x: 7, y: 250)))
    activity.scrolled()
    try await Task.sleep(for: .milliseconds(1100))
    XCTAssertFalse(activity.scrolling)
    XCTAssertTrue(activity.visible)
    activity.setDragging(true)
    activity.setHovering(false)
    XCTAssertTrue(activity.visible)
    activity.reset()
    XCTAssertFalse(activity.visible)
    activity.setHovering(true)
    activity.setHovering(false)
    XCTAssertFalse(activity.visible)
  }

  @MainActor func testLyricScrollerBoundsShortAndLongSongs() {
    let bar = LyricScroller(frame: NSRect(x: 0, y: 0, width: 15, height: 500))
    bar.scrollerStyle = .legacy
    for (proportion, expected): (CGFloat, CGFloat) in [
      (0.01, 34), (0.12, 60), (0.4, 200), (0.9, 450),
    ] {
      bar.knobProportion = proportion
      XCTAssertEqual(bar.knobProportion * bar.bounds.height, expected, accuracy: 1)
      bar.doubleValue = 0
      let first = bar.rect(for: .knob)
      bar.doubleValue = 1
      let last = bar.rect(for: .knob)
      XCTAssertGreaterThan(first.width, 6)
      XCTAssertLessThan(first.minY, last.minY)
      XCTAssertEqual(last.maxY, bar.bounds.maxY, accuracy: 4)
    }
    bar.knobProportion = 1
    XCTAssertEqual(bar.knobProportion, 1)
  }

  @MainActor func testLyricScrollerPreservesVisibleFractionInCompactWindows() {
    let bar = LyricScroller(frame: NSRect(x: 0, y: 0, width: 15, height: 280))
    bar.knobProportion = 0.75
    XCTAssertEqual(bar.knobProportion, 0.75, accuracy: 0.001)
  }

  func testImmersiveLyricHierarchy() {
    for width: CGFloat in [280, 340, 410, 480, 540, 600] {
      let sizes = [0.85, 1.0, 1.18, 1.35].map {
        LyricTypography(width: width, preset: $0, translationRatio: 0.72)
      }
      XCTAssertTrue((14...15).contains(sizes[0].resting))
      XCTAssertTrue((17...18).contains(sizes[0].current))
      for (smaller, larger) in zip(sizes, sizes.dropFirst()) {
        XCTAssertLessThan(smaller.resting, larger.resting)
        XCTAssertLessThan(smaller.current, larger.current)
      }
      for size in sizes {
        XCTAssertEqual(size.current / size.resting, 1.2, accuracy: 0.04)
        XCTAssertGreaterThanOrEqual(size.translation, 11)
        XCTAssertLessThan(size.translation, size.resting)
        XCTAssertGreaterThanOrEqual(size.spacing, 18)
      }
    }
  }

  func testTranslationSizeDoesNotRescaleOriginals() {
    let small = LyricTypography(width: 480, preset: 0.85, translationRatio: 0.55)
    let large = LyricTypography(width: 480, preset: 0.85, translationRatio: 1)
    XCTAssertEqual(small.resting, 15)
    XCTAssertEqual(small.current, 18)
    XCTAssertEqual(small.translation, 11)
    XCTAssertEqual(large.translation, 15)
    XCTAssertEqual(small.current, large.current)
    XCTAssertEqual(small.resting, large.resting)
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
