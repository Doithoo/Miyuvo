import AppKit
import Observation
import XCTest

@testable import Miyuvo

final class PlaybackEfficiencyTests: XCTestCase {
  @MainActor func testSidebarUpdatesCommandsOnlyAtNavigationBoundaries() async {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let lib = Library(root: root)
    defer {
      lib.flush()
      try? FileManager.default.removeItem(at: root)
    }
    XCTAssertTrue(lib.exploring)
    XCTAssertFalse(lib.canGoBack)
    lib.go(.recent)
    XCTAssertFalse(lib.exploring)
    XCTAssertTrue(lib.canGoBack)
    let changed = expectation(description: "Switching lists leaves window commands unchanged")
    changed.isInverted = true
    withObservationTracking {
      _ = (lib.canGoBack, lib.hasFuture, lib.queueAction, lib.exploring)
    } onChange: {
      changed.fulfill()
    }
    for page in [Page.likes, .recent, .downloads, .local, .recent] {
      lib.go(page)
      XCTAssertEqual(lib.page, page)
    }
    await fulfillment(of: [changed], timeout: 0.03)
    lib.go(.queue)
    XCTAssertTrue(lib.showingQueue)
    lib.back()
    XCTAssertFalse(lib.showingQueue)
    XCTAssertTrue(lib.hasFuture)
    lib.forward()
    XCTAssertTrue(lib.showingQueue)
    XCTAssertFalse(lib.hasFuture)
    lib.back()
    lib.go(.charts)
    XCTAssertTrue(lib.exploring)
    XCTAssertFalse(lib.hasFuture)
    while !lib.past.isEmpty { lib.back() }
    XCTAssertFalse(lib.canGoBack)
    XCTAssertEqual(lib.page, .discover)
  }

  @MainActor func testMainWindowClosureAndReopenAreIndependentOfMinimize() async throws {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let hook = MainWindowClose.Hook()
    var closed = 0
    var opened = 0
    hook.willClose = { closed += 1 }
    hook.didReopen = { opened += 1 }
    window.contentView?.addSubview(hook)
    NotificationCenter.default.post(name: NSWindow.didMiniaturizeNotification, object: window)
    NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: NSWindow())
    XCTAssertEqual(closed, 0)
    window.close()
    XCTAssertEqual(closed, 1)
    NotificationCenter.default.post(name: NSWindow.didBecomeMainNotification, object: window)
    XCTAssertEqual(opened, 1)
    hook.removeFromSuperview()
    NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: window)
    XCTAssertEqual(closed, 1)
  }

  @MainActor func testBackgroundGracePeriodAndNavigation() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let library = Library(root: root)
    let player = Player(library, system: false)
    defer {
      player.setMainWindowClosed(false)
      player.shutdown()
      try? FileManager.default.removeItem(at: root)
    }
    library.go(.recent)
    player.mainWindowVisible = false
    player.releaseClosedWindow()
    XCTAssertFalse(player.contentReleased)
    player.setMainWindowClosed(true)
    library.windowOffset = (.recent, 148)
    XCTAssertFalse(player.contentReleased)
    player.setMainWindowClosed(false)
    XCTAssertNil(library.windowOffset)
    player.releaseClosedWindow()
    XCTAssertFalse(player.contentReleased)
    player.setMainWindowClosed(true)
    library.windowOffset = (.recent, 480)
    player.releaseClosedWindow()
    XCTAssertTrue(player.contentReleased)
    XCTAssertEqual(library.windowOffset?.y, 480)
    library.go(.likes)
    XCTAssertNil(library.windowOffset)
    player.setMainWindowClosed(false)
    XCTAssertFalse(player.contentReleased)
    XCTAssertEqual(library.page, .likes)
  }

  @MainActor func testCachePressureDoesNotInvalidateDisplayedImages() async throws {
    defer {
      Cover.setBackground(false, artwork: nil)
      Cover.setPressure(false)
    }
    let key = Cover.Request(key: "pool", pixels: 96)
    let first = await Cover.load(key.key, pixels: 96)
    XCTAssertNotNil(first)
    XCTAssertTrue(Cover.cached(key) === first)
    let current = Cover.Request(key: "moon", pixels: 192)
    let thumbnail = await Cover.load(current.key, pixels: current.pixels)
    XCTAssertNotNil(thumbnail)
    Cover.setBackground(true, artwork: current.key)
    XCTAssertTrue(Cover.cached(current) === thumbnail)
    XCTAssertNil(Cover.cached(key))
    XCTAssertEqual(first?.size.width, 96)
    let next = await Cover.load(key.key, pixels: 96)
    XCTAssertNotNil(next)
    Cover.setPressure(true)
    XCTAssertNil(Cover.cached(current))
    XCTAssertNil(Cover.cached(key))
    Cover.setBackground(false, artwork: nil)
    Cover.setPressure(false)
    let again = await Cover.load(key.key, pixels: 96)
    XCTAssertTrue(Cover.cached(key) === again)
  }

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
