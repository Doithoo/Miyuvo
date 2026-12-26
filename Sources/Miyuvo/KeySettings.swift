import Carbon.HIToolbox
import SwiftUI

struct KeyChord: Codable, Equatable, Hashable {
  var code: Int
  var modifiers: Int
  var key: String
  static let defaults = [
    KeyChord(code: kVK_Space, modifiers: controlKey | optionKey, key: "空格"),
    KeyChord(code: kVK_LeftArrow, modifiers: controlKey | optionKey, key: "←"),
    KeyChord(code: kVK_RightArrow, modifiers: controlKey | optionKey, key: "→"),
  ]
  var label: String {
    [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].compactMap {
      modifiers & $0.0 == 0 ? nil : $0.1
    }.joined() + key
  }
  static func valid(_ items: [Self]) -> Bool {
    items.count == 3 && Set(items.map { "\($0.code)-\($0.modifiers)" }).count == 3
      && items.allSatisfy {
        (0...127).contains($0.code) && $0.modifiers & (controlKey | optionKey | cmdKey) != 0
          && $0.modifiers & ~(controlKey | optionKey | cmdKey | shiftKey) == 0 && !$0.key.isEmpty
      }
  }
  static func from(_ event: NSEvent) -> Self? {
    let code = Int(event.keyCode)
    let flags = event.modifierFlags
    var mask = 0
    if flags.contains(.command) { mask |= cmdKey }
    if flags.contains(.option) { mask |= optionKey }
    if flags.contains(.control) { mask |= controlKey }
    guard mask != 0 else { return nil }
    if flags.contains(.shift) { mask |= shiftKey }
    let arrows = [
      kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
      kVK_Space: "空格",
    ]
    guard let key = arrows[code] ?? event.charactersIgnoringModifiers?.uppercased(),
      arrows[code] != nil
        || (key.count == 1 && (key.first?.isLetter == true || key.first?.isNumber == true))
    else { return nil }
    return Self(code: code, modifiers: mask, key: key)
  }
}
struct KeySettings: View {
  @Environment(Player.self) var player
  @State private var recording: Int?
  @State private var monitor: Any?
  @State private var wasEnabled = false
  @Environment(\.settingSpotlight) private var spotlight
  @State private var expanded = false
  private var manager: Shortcuts { player.shortcuts }
  var body: some View {
    Section("全局快捷键") {
      Toggle(
        "启用全局快捷键",
        isOn: Binding(
          get: { recording == nil ? manager.enabled : wasEnabled }, set: { player.enableKeys($0) })
      ).disabled(recording != nil).setting(.global)
      ForEach(0..<3, id: \.self) { index in
        LabeledContent(["播放或暂停", "上一首", "下一首"][index]) {
          Button(recording == index ? "按组合键 · Esc 取消" : manager.chords[index].label) {
            if recording == index { finish() } else { begin(index) }
          }.disabled(recording != nil && recording != index)
        }
      }
      HStack {
        Button("恢复默认") {
          manager.apply(KeyChord.defaults, player: player, enabled: manager.enabled)
        }.disabled(recording != nil)
        Text(manager.issue ?? "请搭配 ⌘、⌥ 或 ⌃ 使用字母、数字、方向键或空格。").font(.callout).foregroundStyle(
          .secondary)
      }
    }.onDisappear { finish() }.onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
    ) { _ in finish() }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
      finish()
    }
    Section {
      DisclosureGroup("窗口内快捷键", isExpanded: $expanded) {
        WindowShortcuts()
      }.setting(.windowKeys).onChange(of: spotlight, initial: true) {
        if spotlight == .windowKeys { expanded = true }
      }
    }
  }
  private func begin(_ index: Int) {
    wasEnabled = manager.enabled
    manager.stop()
    manager.issue = nil
    recording = index
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      guard !event.isARepeat else { return nil }
      if event.keyCode == kVK_Escape {
        finish()
        return nil
      }
      guard let chord = KeyChord.from(event) else {
        manager.issue = "请使用带修饰键的字母、数字、方向键或空格。"
        return nil
      }
      var next = manager.chords
      next[index] = chord
      finish(next)
      return nil
    }
  }
  private func finish(_ next: [KeyChord]? = nil) {
    guard recording != nil else { return }
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    recording = nil
    manager.apply(next ?? manager.chords, player: player, enabled: wasEnabled)
  }
}

struct WindowShortcuts: View {
  var aligned = false
  @ViewBuilder private func shortcut(_ name: String, value: String) -> some View {
    if aligned {
      HStack {
        Text(name)
        Spacer()
        Text(value).fontWeight(.medium).foregroundStyle(.secondary)
      }
    } else {
      LabeledContent(name, value: value)
    }
  }
  var body: some View {
    Group {
      shortcut("搜索音乐或设置", value: "⌘F")
      shortcut("播放或暂停", value: "空格 / ⌘P")
      shortcut("上一首、下一首", value: "⌘← / ⌘→")
      shortcut("快退、快进 10 秒", value: "← / →")
      shortcut("选择歌曲、播放所选", value: "↑ ↓ / 回车")
      shortcut("展开或收起正在播放", value: "⌘回车")
      shortcut("关闭面板或收起正在播放", value: "Esc")
      shortcut("主页、歌单广场、排行榜", value: "⌘1 / ⌘2 / ⌘3")
      shortcut("播放队列、已下载", value: "⌘4 / ⌘5")
      shortcut("迷你播放器、桌面歌词", value: "⇧⌘M / ⇧⌘L")
      shortcut("导入音乐、新建歌单", value: "⌘O / ⌘N")
      shortcut("设置、播放音源与导入", value: "⌘, / ⇧⌘,")
      Text("编辑文字或输入法选词时，方向键用于移动光标或选择候选词。").font(.callout).foregroundStyle(.secondary)
    }
  }
}
