import AppKit
import XCTest

@testable import Miyuvo

@MainActor final class DockMenuTests: XCTestCase {
  func testDockControls() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let library = Library(root: root)
    let player = Player(library, system: false)
    let lifecycle = Lifecycle()
    defer {
      player.shutdown()
      library.flush()
      try? FileManager.default.removeItem(at: root)
    }
    let app = NSApplication.shared
    XCTAssertNil(lifecycle.applicationDockMenu(app))
    lifecycle.player = player
    func snapshot() throws -> NSMenu { try XCTUnwrap(lifecycle.applicationDockMenu(app)) }
    func perform(_ name: String, on menu: NSMenu) throws {
      let item = try XCTUnwrap(menu.item(withTitle: name))
      XCTAssertTrue(item.isEnabled)
      XCTAssertTrue(app.sendAction(try XCTUnwrap(item.action), to: item.target, from: item))
    }
    let empty = try snapshot()
    for title in ["播放", "下一首", "上一首"] {
      XCTAssertFalse(try XCTUnwrap(empty.item(withTitle: title)).isEnabled)
    }
    XCTAssertFalse(empty.items.first!.isSeparatorItem)
    XCTAssertFalse(empty.items.last!.isSeparatorItem)
    player.shuffle = false
    player.loop = .off
    try perform("随机播放", on: empty)
    XCTAssertTrue(player.shuffle)
    let enabled = try snapshot()
    XCTAssertEqual(enabled.item(withTitle: "随机播放")?.state, .on)
    let modes = try XCTUnwrap(enabled.item(withTitle: "重复播放")?.submenu)
    XCTAssertEqual(modes.item(withTitle: "关闭")?.state, .on)
    try perform("单曲循环", on: modes)
    XCTAssertEqual(player.loop, .one)
    let next = try XCTUnwrap(try snapshot().item(withTitle: "重复播放")?.submenu)
    XCTAssertEqual(next.items.filter { $0.state == .on }.map(\.title), ["单曲循环"])
    try perform("列表循环", on: next)
    XCTAssertEqual(player.loop, .all)
    var song = Catalog.stations[0]
    song.name = "月光\n" + String(repeating: "A", count: 80)
    player.append([song])
    let single = try snapshot()
    XCTAssertTrue(single.items[0].title.hasPrefix("已暂停 · 月光 "))
    XCTAssertTrue(single.items[0].title.hasSuffix("…"))
    XCTAssertFalse(single.items[0].isEnabled)
    XCTAssertTrue(try XCTUnwrap(single.item(withTitle: "播放")).isEnabled)
    XCTAssertFalse(try XCTUnwrap(single.item(withTitle: "下一首")).isEnabled)
    player.append([Catalog.stations[1]])
    player.index = 1
    try perform("喜欢", on: single)
    XCTAssertTrue(library.liked(song))
    XCTAssertFalse(library.liked(Catalog.stations[1]))
    player.index = 0
    let several = try snapshot()
    try perform("取消喜欢", on: several)
    XCTAssertFalse(library.liked(song))
    for title in ["下一首", "上一首"] {
      XCTAssertTrue(try XCTUnwrap(several.item(withTitle: title)).isEnabled)
    }
    player.playing = true
    player.waiting = true
    try perform("取消加载", on: snapshot())
    XCTAssertFalse(player.playing)
    player.playing = true
    try perform("停止直播", on: snapshot())
    XCTAssertFalse(player.playing)
    player.queue[0].source = "local"
    player.playing = true
    let live = try snapshot()
    XCTAssertTrue(live.items[0].title.hasPrefix("正在播放"))
    try perform("暂停", on: live)
    XCTAssertFalse(player.playing)
  }
}
