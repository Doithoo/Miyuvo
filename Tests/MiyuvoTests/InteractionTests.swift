import XCTest

@testable import Miyuvo

final class InteractionTests: XCTestCase {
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
}
