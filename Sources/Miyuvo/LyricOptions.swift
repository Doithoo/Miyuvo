import SwiftUI

struct LyricOptions: Codable, Equatable {
  var translation = true
  var size = 1.0
  var locked = false
  var hidePaused = false
  var opacity = 0.55
  var menu = false
  private var offsets = [String: Double]()
  subscript(_ id: String) -> Double {
    get { offsets[id] ?? 0 }
    set {
      let value = min(30, max(-30, (newValue * 10).rounded() / 10))
      offsets[id] = value == 0 ? nil : value
    }
  }
}
extension Line {
  var original: String { String(text.prefix { !$0.isNewline }) }
  var translation: String { String(text.dropFirst(original.count).drop(while: { $0.isNewline })) }
}
extension Player {
  var delay: Double {
    get { current.map { words[$0.id] } ?? 0 }
    set { if let song = current { words[song.id] = newValue } }
  }
  var activeLine: Int? { Line.active(lyrics, at: progress.elapsed - delay) }
}
struct LyricTiming: View {
  @Environment(Player.self) var player
  var body: some View {
    HStack(spacing: 10) {
      Glyph("minus.circle", "歌词提前 0.1 秒", 16) { player.delay -= 0.1 }
      Text(String(format: "%+.1f 秒", player.delay)).monospacedDigit().frame(width: 68)
      Glyph("plus.circle", "歌词延后 0.1 秒", 16) { player.delay += 0.1 }
      Button("重置") { player.delay = 0 }.disabled(player.delay == 0)
    }.disabled(player.current == nil)
  }
}
struct LyricSettings: View {
  @Environment(Player.self) var player
  @AppStorage("showStatusPlayer") var show = true
  var body: some View {
    @Bindable var player = player
    Form {
      Section("同步歌词") {
        Toggle("显示同一时间的译文", isOn: $player.words.translation)
        Picker("字号", selection: $player.words.size) {
          Text("小").tag(0.85)
          Text("标准").tag(1.0)
          Text("大").tag(1.18)
          Text("更大").tag(1.35)
        }.pickerStyle(.segmented)
        LabeledContent("当前歌曲校准") { LyricTiming() }
        Text("正值让歌词延后，负值让歌词提前。每首歌单独记忆，译文取决于歌词来源。").font(.callout).foregroundStyle(.secondary)
      }
      Section("桌面歌词") {
        Toggle(
          "显示桌面歌词",
          isOn: Binding(
            get: { player.panels.lyricsVisible },
            set: { if $0 != player.panels.lyricsVisible { player.panels.toggleLyrics(player) } }))
        Toggle("锁定并允许鼠标穿透", isOn: $player.words.locked)
        Toggle("暂停时隐藏", isOn: $player.words.hidePaused)
        Slider(value: $player.words.opacity, in: 0...0.9) { Text("背景不透明度") }
      }
      Section("菜单栏") {
        Toggle("显示当前歌词", isOn: $player.words.menu).onChange(of: player.words.menu) { _, value in
          if value { show = true }
        }
        if !show { Text("请在通用设置中开启菜单栏播放器。").foregroundStyle(.secondary) }
      }
    }
  }
}
struct StatusLyric: View {
  let player: Player
  var body: some View {
    if player.words.menu, player.playing, let i = player.activeLine {
      let title = player.lyrics[i].original
      Text(verbatim: String(title.prefix(16)) + (title.count > 16 ? "…" : ""))
    } else {
      Image(systemName: "waveform").accessibilityLabel("Miyuvo")
    }
  }
}
