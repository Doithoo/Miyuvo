import SwiftUI
import XCTest

@testable import Miyuvo

@MainActor final class StatusMenuTests: XCTestCase {
  func testSoloTemplateHasOneHeadAndNoTile() async throws {
    let image = SoloMark.monogram
    XCTAssertTrue(image.isTemplate)
    XCTAssertEqual(image.size, NSSize(width: 18, height: 18))
    for scale: CGFloat in [1, 2] {
      let renderer = ImageRenderer(content: SoloMark().foregroundStyle(.white))
      renderer.scale = scale
      let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
      let side = Int(18 * scale)
      XCTAssertEqual(bitmap.pixelsWide, side)
      XCTAssertEqual(bitmap.pixelsHigh, side)
      func alpha(_ x: Int, _ y: Int) throws -> CGFloat {
        try XCTUnwrap(bitmap.colorAt(x: Int(CGFloat(x) * scale), y: Int(CGFloat(y) * scale)))
          .alphaComponent
      }
      // The left note and both peaks of the M remain legible at menu bar sizes.
      for (x, y) in [(4, 14), (7, 3), (14, 3)] {
        XCTAssertGreaterThan(try alpha(x, y), 0.6)
      }
      for (x, y) in [(1, 1), (10, 2), (12, 12), (14, 14), (16, 16)] {
        XCTAssertLessThan(try alpha(x, y), 0.1)
      }
    }
  }

  func testMenuFollowsSystemAndRespectsExplicitAppearance() async throws {
    let light = try XCTUnwrap(NSAppearance(named: .aqua))
    let dark = try XCTUnwrap(NSAppearance(named: .darkAqua))
    for system in [light, dark] {
      for preference in [nil, "unknown", Appearance.system.rawValue] {
        XCTAssertTrue(StatusMenu.appearance(for: preference, system: system) === system)
      }
      XCTAssertEqual(
        StatusMenu.appearance(for: Appearance.light.rawValue, system: system).name, .aqua)
      XCTAssertEqual(
        StatusMenu.appearance(for: Appearance.dark.rawValue, system: system).name, .darkAqua)
    }
  }

  func testSecondaryClickLeavesOrdinaryClicksAlone() async {
    XCTAssertTrue(StatusMenu.isSecondary(.rightMouseDown, flags: []))
    XCTAssertTrue(StatusMenu.isSecondary(.leftMouseDown, flags: [.control]))
    XCTAssertFalse(StatusMenu.isSecondary(.leftMouseDown, flags: []))
    XCTAssertFalse(StatusMenu.isSecondary(.leftMouseDown, flags: [.command]))
    XCTAssertFalse(StatusMenu.isSecondary(.rightMouseUp, flags: []))
  }

  func testMenuTracksPlaybackAndActionTargets() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let library = Library(root: root)
    let player = Player(library, system: false)
    let lifecycle = Lifecycle()
    defer {
      lifecycle.statusMenu.stop()
      player.shutdown()
      library.flush()
      try? FileManager.default.removeItem(at: root)
    }
    let app = NSApplication.shared
    XCTAssertNil(lifecycle.statusPlayerMenu())
    lifecycle.player = player
    func menu() throws -> NSMenu { try XCTUnwrap(lifecycle.statusPlayerMenu()) }
    func perform(_ title: String, on menu: NSMenu) throws {
      let item = try XCTUnwrap(menu.item(withTitle: title))
      XCTAssertTrue(item.isEnabled)
      XCTAssertTrue(app.sendAction(try XCTUnwrap(item.action), to: item.target, from: item))
    }

    let empty = try menu()
    XCTAssertEqual(
      empty.appearance?.name,
      StatusMenu.appearance(
        for: UserDefaults.standard.string(forKey: "appearance"), system: app.effectiveAppearance
      ).name)
    for title in ["播放", "上一首", "下一首"] {
      XCTAssertFalse(try XCTUnwrap(empty.item(withTitle: title)).isEnabled)
    }
    XCTAssertNil(empty.item(withTitle: "喜欢"))
    XCTAssertEqual(empty.items.last?.title, "退出 Miyuvo")
    var opened = [String]()
    lifecycle.statusMenu.openMain = { opened.append("main") }
    lifecycle.statusMenu.openSettings = { opened.append("settings") }
    try perform("显示主窗口", on: empty)
    try perform("设置…", on: empty)
    XCTAssertEqual(opened, ["main", "settings"])

    var song = Catalog.stations[0]
    song.name = "第一行\n" + String(repeating: "长", count: 50)
    player.append([song])
    let single = try menu()
    let heading = try XCTUnwrap(single.items.first)
    XCTAssertTrue(heading.isSectionHeader)
    XCTAssertTrue(heading.title.hasPrefix("已暂停 · 第一行 "))
    XCTAssertTrue(heading.title.hasSuffix("…"))
    XCTAssertFalse(try XCTUnwrap(single.item(withTitle: "下一首")).isEnabled)
    for item in single.items where item.action != nil {
      XCTAssertNotNil(item.image, item.title)
      XCTAssertTrue(item.target === lifecycle)
    }

    player.append([Catalog.stations[1]])
    player.index = 1
    try perform("喜欢", on: single)
    XCTAssertTrue(library.liked(song))
    XCTAssertFalse(library.liked(Catalog.stations[1]))
    player.index = 0
    let queue = try menu()
    try perform("取消喜欢", on: queue)
    XCTAssertFalse(library.liked(song))
    for title in ["上一首", "下一首"] {
      XCTAssertTrue(try XCTUnwrap(queue.item(withTitle: title)).isEnabled)
    }
    player.volume = 0.38
    try perform("静音", on: menu())
    XCTAssertEqual(player.volume, 0)
    try perform("取消静音", on: menu())
    XCTAssertEqual(player.volume, 0.38)
    player.playing = true
    player.waiting = true
    try perform("取消加载", on: menu())
    XCTAssertFalse(player.playing)
    player.playing = true
    try perform("停止直播", on: menu())
    XCTAssertFalse(player.playing)
    player.queue[0].source = "local"
    player.playing = true
    try perform("暂停", on: menu())
    XCTAssertFalse(player.playing)
    XCTAssertTrue(try XCTUnwrap(menu().item(withTitle: "播放")).isEnabled)
  }
}
