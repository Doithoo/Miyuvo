import Carbon.HIToolbox
import SwiftUI

@MainActor @Observable final class Shortcuts {
  private static let signature: OSType = 0x4d59_5556
  @ObservationIgnored private weak var player: Player?
  @ObservationIgnored private var keys = [EventHotKeyRef]()
  @ObservationIgnored private var handler: EventHandlerRef?
  var issue: String?
  var chords = KeyChord.defaults
  func restore() {
    if let bytes = UserDefaults.standard.data(forKey: "keyChords"),
      let saved = try? JSONDecoder().decode([KeyChord].self, from: bytes), KeyChord.valid(saved)
    {
      chords = saved
    }
  }
  func apply(_ next: [KeyChord], player: Player, enabled: Bool) {
    let old = chords
    guard KeyChord.valid(next) else {
      setup(player, enabled: enabled)
      issue = issue ?? "组合键重复，已保留原设置。"
      return
    }
    chords = next
    setup(player, enabled: enabled)
    if enabled && !self.enabled {
      chords = old
      setup(player, enabled: true)
      if self.enabled { issue = "组合键已被占用，已恢复原设置。" }
      return
    }
    UserDefaults.standard.set(try? JSONEncoder().encode(chords), forKey: "keyChords")
  }
  private(set) var enabled = false
  func setup(_ player: Player, enabled: Bool) {
    stop()
    issue = nil
    self.player = player
    guard enabled else { return }
    var event = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let status = InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, context in
        guard let event, let context else { return OSStatus(eventNotHandledErr) }
        var key = EventHotKeyID()
        guard
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr, key.signature == 0x4d59_5556
        else { return OSStatus(eventNotHandledErr) }
        MainActor.assumeIsolated {
          let shortcuts = Unmanaged<Shortcuts>.fromOpaque(context).takeUnretainedValue()
          shortcuts.perform(key.id)
        }
        return noErr
      }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
    guard status == noErr else {
      issue = "无法注册系统快捷键"
      return
    }
    for (i, chord) in chords.enumerated() {
      var ref: EventHotKeyRef?
      let key = EventHotKeyID(signature: Self.signature, id: UInt32(i))
      guard
        RegisterEventHotKey(
          UInt32(chord.code), UInt32(chord.modifiers), key, GetApplicationEventTarget(), 0, &ref)
          == noErr, let ref
      else {
        stop()
        issue = "快捷键已被占用，未启用。请检查系统或其他应用的快捷键。"
        return
      }
      keys.append(ref)
    }
    self.enabled = true
  }
  func perform(_ id: UInt32) {
    guard let player else { return }
    switch id {
    case 0: player.toggle()
    case 1: player.previous()
    case 2: player.next()
    default: break
    }
  }
  func stop() {
    keys.forEach { UnregisterEventHotKey($0) }
    keys = []
    enabled = false
    if let handler {
      RemoveEventHandler(handler)
      self.handler = nil
    }
  }
  deinit {
    keys.forEach { UnregisterEventHotKey($0) }
    if let handler { RemoveEventHandler(handler) }
  }
}

struct CompactPlayer: View {
  @Environment(\.activeAccent) private var accent
  @Environment(Player.self) var player
  @Environment(\.openWindow) var openWindow
  @AppStorage("appearance") private var appearance = Appearance.system
  let floating: Bool
  var body: some View {
    let song = player.current
    VStack(spacing: 12) {
      HStack(spacing: 12) {
        Cover(song?.art ?? "", 56.0 / 6, seed: song?.coverSeed ?? "")
          .frame(width: 56, height: 56)
        VStack(alignment: .leading, spacing: 5) {
          HStack(spacing: 6) {
            Text(song?.name ?? "Miyuvo").font(.headline).lineLimit(1)
            if let song { TrackDownloadBadge(store: player.library.downloads, song: song) }
          }
          Text(player.failure ?? song?.artist ?? "尚未播放").foregroundStyle(.secondary).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading)
        if floating {
          Glyph("xmark", "关闭迷你播放器", 12) { player.panels.toggleMini(player) }
        } else {
          Glyph("arrow.up.left.and.arrow.down.right", "显示主窗口", 14) {
            player.setMainWindowClosed(false)
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
          }
        }
      }
      if let song, !song.live { TimelineBar(compact: true) }
      HStack(spacing: 12) {
        Glyph(
          player.panels.lyricsVisible ? "captions.bubble.fill" : "captions.bubble",
          player.panels.lyricsVisible ? "隐藏桌面歌词" : "显示桌面歌词", 15
        ) { player.panels.toggleLyrics(player) }
        .foregroundStyle(player.panels.lyricsVisible ? accent : Color.secondary)
        Spacer(minLength: 0)
        Group {
          Glyph("backward.fill", "上一首") { player.previous() }.disabled(!player.canSkip)
          PlayButton()
          Glyph("forward.fill", "下一首") { player.next() }.disabled(!player.canSkip)
        }.disabled(song == nil)
        Spacer(minLength: 0)
        if let song {
          TrackLikeButton(library: player.library, song: song, size: 15)
        } else {
          Color.clear.frame(width: 29, height: 29)
        }
      }
      if !floating {
        Divider()
        HStack {
          Button(player.panels.miniVisible ? "关闭迷你播放器" : "迷你播放器") {
            player.panels.toggleMini(player)
          }
          Spacer()
          SettingsLink { Image(systemName: "gearshape") }.controlHint("设置")
          Button("退出") { NSApp.terminate(nil) }
        }.buttonStyle(.plain)
      }
    }.padding(17).frame(width: 320)
      .modifier(CompactBackground(floating: floating))
      .preferredColorScheme(appearance.scheme)
  }
}
private struct CompactBackground: ViewModifier {
  let floating: Bool
  @ViewBuilder func body(content: Self.Content) -> some View {
    if floating { content.miyuvoGlass(23) } else { content }
  }
}
