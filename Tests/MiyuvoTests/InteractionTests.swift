import AppKit
import XCTest

@testable import Miyuvo

final class InteractionTests: XCTestCase {
  @MainActor func testSearchFocusHandoffIgnoresLateBlur() {
    let focus = SearchFocus()
    let global = SearchTarget()
    let local = SearchTarget()
    let toolbar = NSTextField()
    let filter = NSTextField()
    global.field = toolbar
    local.field = filter
    focus.toolbar = toolbar
    XCTAssertNil(focus.active)
    focus.begin(global)
    XCTAssertTrue(focus.showingPanel)
    focus.begin(local)
    focus.end(global)
    XCTAssertTrue(focus.active === local)
    XCTAssertFalse(focus.showingPanel)
    focus.dismiss()
    XCTAssertNil(focus.active)
  }

  @MainActor func testClearingSearchFocusPreservesQuery() {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let library = Library(root: root)
    let target = SearchTarget()
    let field = NSTextField()
    library.searchFocus.toolbar = field
    target.field = field
    library.query = "月光"
    library.searchFocus.begin(target)
    library.searchFocus.dismiss()
    XCTAssertFalse(library.searchFocus.showingPanel)
    XCTAssertEqual(library.query, "月光")
    XCTAssertTrue(library.history.isEmpty)
  }

  func testFastHintHandoff() {
    var timing = HintTiming()
    let first = UUID()
    let second = UUID()
    XCTAssertEqual(timing.enter(first, at: 0), 260)
    XCTAssertTrue(timing.reveal(first))
    XCTAssertTrue(timing.leave(first, at: 0.4))
    XCTAssertEqual(timing.enter(second, at: 0.45), 40)
    XCTAssertFalse(timing.reveal(first))
    XCTAssertFalse(timing.leave(first, at: 0.5))
    XCTAssertTrue(timing.reveal(second))
    XCTAssertTrue(timing.leave(second, at: 0.7))
    XCTAssertEqual(timing.enter(first, at: 1.2), 260)
    XCTAssertTrue(timing.leave(first, at: 1.3))
    XCTAssertFalse(timing.reveal(first))
  }
  @MainActor func testListeningPanelsDismissBeforeListeningAndResetOnNavigation() {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let lib = Library(root: root)
    for panel in [Library.ListeningPanel.pulse, .lyrics, .volume, .information] {
      lib.listening = true
      lib.controlsIdle = true
      let presented = lib.presentation(panel)
      presented.wrappedValue = true
      XCTAssertFalse(lib.controlsIdle)
      XCTAssertTrue(presented.wrappedValue)
      lib.cancelListening()
      XCTAssertTrue(lib.listening)
      XCTAssertFalse(presented.wrappedValue)
      lib.cancelListening()
      XCTAssertFalse(lib.listening)
    }
    lib.listening = true
    lib.presentation(.lyrics).wrappedValue = true
    lib.presentation(.volume).wrappedValue = true
    lib.presentation(.lyrics).wrappedValue = false
    XCTAssertEqual(lib.listeningPanel, .volume)
    lib.go(.likes)
    XCTAssertNil(lib.listeningPanel)
    lib.presentation(.pulse).wrappedValue = true
    XCTAssertNil(lib.listeningPanel)
  }

  @MainActor func testListeningMenuReflectsEffectiveRateAndSleepState() {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let player = Player(Library(root: root), system: false)
    defer { player.shutdown() }
    player.queue = [
      LX.song(source: "wy", name: "test", artist: "a", duration: 130, meta: ["songId": 11])
    ]
    XCTAssertNil(player.listeningSpeedIndicator)
    XCTAssertEqual(player.listeningOptionsHint, "播放选项")
    player.speed = 1.25
    player.stopAtTrackEnd()
    XCTAssertEqual(player.listeningSpeedIndicator, "1.25×")
    XCTAssertEqual(player.listeningOptionsHint, "播放选项 · 1.25× · 定时停止 · 播完这首停止")
    player.setSleep(minutes: 15)
    XCTAssertTrue(player.listeningOptionsHint.contains(player.sleepHint))
    player.queue = [Catalog.stations[0]]
    XCTAssertNil(player.listeningSpeedIndicator)
    XCTAssertFalse(player.listeningOptionsHint.contains("1.25×"))
    player.setSleep(minutes: nil)
    XCTAssertEqual(player.listeningOptionsHint, "播放选项")
    player.queue[0].source = "local"
    XCTAssertEqual(player.listeningSpeedIndicator, "1.25×")
    player.speed = 1
    XCTAssertNil(player.listeningSpeedIndicator)
  }

  @MainActor func testQueueToggle() async {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let lib = Library(root: root)
    lib.go(.likes)
    for _ in 0..<4 {
      lib.toggleQueue()
      XCTAssertTrue(lib.showingQueue)
      XCTAssertEqual(lib.queueAction, "收起播放队列")
      lib.toggleQueue()
      XCTAssertEqual(lib.page, .likes)
      XCTAssertEqual(lib.past, [.discover])
    }
    lib.listening = true
    lib.toggleQueue()
    XCTAssertTrue(lib.showingQueue)
    lib.toggleQueue()
    XCTAssertTrue(lib.listening)
    XCTAssertEqual(lib.page, .likes)
    lib.listening = false
    lib.go(.queue)
    lib.listening = true
    lib.toggleQueue()
    XCTAssertTrue(lib.showingQueue)
    lib.toggleQueue()
    XCTAssertTrue(lib.listening)
    lib.back()
    XCTAssertTrue(lib.showingQueue)
    lib.toggleQueue()
    XCTAssertEqual(lib.page, .likes)
    lib.go(.downloads)
    lib.toggleQueue()
    lib.back()
    XCTAssertEqual(lib.page, .downloads)
  }
  @MainActor func testSleepIndicator() async {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let player = Player(Library(root: root), system: false)
    defer { player.shutdown() }
    XCTAssertFalse(player.sleepActive)
    player.setSleep(minutes: 15)
    XCTAssertTrue(player.sleepActive)
    player.setSleep(minutes: nil)
    XCTAssertFalse(player.sleepActive)
    player.queue = [
      LX.song(source: "wy", name: "test", artist: "a", duration: 130, meta: ["songId": 11])
    ]
    player.stopAtTrackEnd()
    XCTAssertTrue(player.sleepActive)
    player.setSleep(minutes: nil)
    XCTAssertFalse(player.sleepActive)
  }

  func testTrackSelectionDistinguishesDuplicatesAndReplacedRows() {
    let rows = Array(Catalog.stations.prefix(2))
    let first = TrackSelection(id: rows[0].id, position: 0)
    let duplicate = TrackSelection(id: rows[0].id, position: 1)
    XCTAssertNotEqual(first, duplicate)
    XCTAssertEqual(duplicate.matchingID(in: [rows[0], rows[0]]), rows[0].id)
    XCTAssertNil(duplicate.matchingID(in: rows))
    XCTAssertEqual(duplicate.matchingID(in: rows, allowReordering: true), rows[0].id)
    XCTAssertNil(duplicate.matchingID(in: [rows[0]]))
  }

  func testCloseDialogResponses() {
    XCTAssertEqual(MainCloseAction.choice(for: .alertFirstButtonReturn), .background)
    XCTAssertEqual(MainCloseAction.choice(for: .alertSecondButtonReturn), .quit)
    XCTAssertNil(MainCloseAction.choice(for: .alertThirdButtonReturn))
    XCTAssertNil(MainCloseAction.choice(for: .abort))
  }

  @MainActor func testCloseHookOnlyHandlesItsOwnWindow() throws {
    _ = NSApplication.shared
    let main = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 480, height: 250),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    main.isReleasedWhenClosed = false
    defer { main.close() }
    let button = try XCTUnwrap(main.standardWindowButton(.closeButton))
    let originalTarget = button.target
    let originalAction = button.action
    let hook = MainWindowClose.Hook()
    var calls = 0
    hook.request = { window in
      XCTAssertTrue(window === main)
      calls += 1
    }
    main.contentView?.addSubview(hook)
    hook.install()
    button.performClick(nil)
    XCTAssertEqual(calls, 1)
    hook.removeFromSuperview()
    XCTAssertTrue(button.target === originalTarget)
    XCTAssertEqual(button.action, originalAction)
    XCTAssertTrue(StatusLyric.monogram.isTemplate)
    XCTAssertEqual(StatusLyric.monogram.size, NSSize(width: 18, height: 18))
  }

  @MainActor func testDownloadShortcutMatchesConfirmation() {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let downloads = Library(root: root).downloads
    let song = LX.song(source: "wy", name: "test", artist: "a", duration: 130, meta: ["songId": 11])
    var local = song
    local.source = "local"
    var publicSong = Catalog.stations[0]
    publicSong.source = "audius"
    let songs = [local, Catalog.stations[1], song, publicSong]
    XCTAssertEqual(songs.filter { $0.supportsDownload }, [song, publicSong])
    downloads.ask(songs)
    XCTAssertEqual(downloads.pending, [song, publicSong])
  }
}
