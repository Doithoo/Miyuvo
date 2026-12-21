import AppKit
import Carbon.HIToolbox
import XCTest

@testable import Miyuvo

final class PlaybackInputTests: XCTestCase {
  @MainActor func testPlaybackDetailsFollowCurrentSourceAndRequestedQuality() {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let player = Player(Library(root: root), system: false)
    defer { player.shutdown() }
    var song = Catalog.stations[0]
    player.append([song])
    XCTAssertEqual(player.playbackDetails.first, "来源 · 网络电台")
    song.source = "local"
    player.queue = [song]
    XCTAssertEqual(player.playbackDetails.first, "来源 · 本地文件")
    song.source = "mg"
    song.meta = "{}"
    player.queue = [song]
    XCTAssertEqual(player.origin, "咪咕")
    player.route = "测试音源 · 酷我 · 320k"
    XCTAssertEqual(player.origin, player.route)
    XCTAssertEqual(player.playbackDetails.first, "来源与请求音质 · 测试音源 · 酷我 · 320k")
    player.route = "已下载"
    XCTAssertEqual(player.playbackDetails.first, "来源 · 已下载 · 咪咕")
  }

  func testOnlyScrollOverSpeakerWithNoMomentumChangesVolume() {
    var scroll = VolumeScroll()
    func accepts(_ x: CGFloat, _ phase: NSEvent.Phase = [], momentum: NSEvent.Phase = []) -> Bool {
      scroll.accepts(
        point: CGPoint(x: x, y: 15), bounds: CGRect(x: 0, y: 0, width: 30, height: 30),
        phase: phase, momentum: momentum)
    }
    XCTAssertFalse(accepts(-25))
    XCTAssertTrue(accepts(15))
    XCTAssertFalse(accepts(50, .began))
    XCTAssertFalse(accepts(15, .changed))
    XCTAssertTrue(accepts(15, .began))
    XCTAssertTrue(accepts(15, .changed))
    XCTAssertFalse(accepts(40, .changed))
    XCTAssertFalse(accepts(15, momentum: .changed))
  }

  func testWheelDirectionAndLimits() {
    var scroll = VolumeScroll()
    XCTAssertEqual(scroll.percentChange(x: 0, y: 1, precise: false, inverted: false, time: 0), 3)
    XCTAssertEqual(scroll.percentChange(x: 0, y: -4, precise: false, inverted: true, time: 1), 3)
    XCTAssertEqual(scroll.percentChange(x: 0, y: -4, precise: false, inverted: false, time: 2), -3)
    XCTAssertEqual(VolumeScroll.adjust(0.65, by: 3), 0.68)
    XCTAssertEqual(VolumeScroll.adjust(0.99, by: 3), 1)
    XCTAssertEqual(VolumeScroll.adjust(0.02, by: -3), 0)
  }

  func testTrackpadAccumulatesOnlyWithinOneDirectionAndGesture() {
    var scroll = VolumeScroll()
    func step(_ y: CGFloat, at time: Double = 1, x: CGFloat = 0) -> Int {
      scroll.percentChange(x: x, y: y, precise: true, inverted: false, time: time)
    }
    XCTAssertEqual(step(10, x: 30), 0)
    for _ in 0..<5 { XCTAssertEqual(step(1), 0) }
    XCTAssertEqual(step(1), 1)
    XCTAssertEqual(step(-5), 0)
    XCTAssertEqual(step(2), 0)
    XCTAssertEqual(step(4, at: 2), 0)
    XCTAssertEqual(step(8, at: 2.1), 2)
    XCTAssertEqual(step(-480, at: 2.2), -6)
  }

  @MainActor func testOnlyPlainHorizontalArrowsSeek() {
    XCTAssertEqual(WindowInput.skipDirection(keyCode: kVK_LeftArrow, flags: []), .backward)
    XCTAssertEqual(
      WindowInput.skipDirection(keyCode: kVK_RightArrow, flags: [.numericPad, .function]), .forward)
    for flag: NSEvent.ModifierFlags in [.command, .option, .shift, .control, [.command, .option]] {
      XCTAssertNil(WindowInput.skipDirection(keyCode: kVK_LeftArrow, flags: flag))
    }
    XCTAssertNil(WindowInput.skipDirection(keyCode: kVK_DownArrow, flags: []))
  }

  @MainActor func testSkipStaysPausedAndHonorsBoundariesAndLiveRadio() {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let player = Player(Library(root: root), system: false)
    defer { player.shutdown() }
    XCTAssertFalse(player.canSeek)
    var track = Catalog.stations[0]
    track.source = "local"
    track.duration = 26
    player.append([track, Catalog.stations[0]])
    player.speed = 1.5
    player.skip(.forward)
    player.skip(.forward)
    XCTAssertEqual(player.progress.elapsed, 20)
    player.skip(.forward)
    XCTAssertEqual(player.progress.elapsed, 26)
    player.skip(.backward)
    XCTAssertEqual(player.progress.elapsed, 16)
    player.seek(4)
    player.skip(.backward)
    XCTAssertEqual(player.progress.elapsed, 0)
    XCTAssertFalse(player.playing)
    XCTAssertEqual(player.speed, 1.5)
    player.index = 1
    XCTAssertFalse(player.canSeek)
    player.skip(.forward)
    XCTAssertEqual(player.progress.elapsed, 0)
  }
}
