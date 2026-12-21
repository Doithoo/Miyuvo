import SwiftUI

enum PulseStyle: String, CaseIterable {
  case columns, strings, minimal

  var title: String {
    switch self {
    case .columns: "光柱"
    case .strings: "琴弦"
    case .minimal: "极简"
    }
  }

  func description(lyrics: Bool, playing: Bool) -> String {
    switch self {
    case .columns: playing ? "光柱随音乐起落，颜色取自封面" : "播放后，光柱会随音乐起落"
    case .strings:
      if lyrics {
        playing ? "有歌词时，琴弦只保留封面柔光" : "本曲有歌词，播放后仅显示柔光"
      } else {
        playing ? "线条随音乐在封面两侧流动" : "播放后，琴弦会在封面两侧流动"
      }
    case .minimal: "保留封面，隐藏沉浸页律动"
    }
  }
}

struct PulseStylePicker: View {
  @Environment(Player.self) private var player

  var body: some View {
    @Bindable var player = player
    Picker("沉浸播放样式", selection: $player.pulseStyle) {
      ForEach(PulseStyle.allCases, id: \.self) { style in
        Text(style.title).tag(style)
      }
    }.pickerStyle(.segmented).disabled(!player.showPulse)
  }
}

struct PulseControls: View {
  @Environment(Library.self) private var library
  @Environment(Player.self) private var player
  @Environment(\.activeAccent) private var accent
  @Environment(\.accessibilityReduceMotion) private var reduce

  private var hint: String {
    if !player.showPulse { return "开启音乐律动即可切换样式" }
    if player.pulseStyle != .minimal {
      if reduce { return "系统已开启「减少动态效果」" }
      if player.current?.live == true { return "直播期间不显示律动" }
    }
    return player.pulseStyle.description(
      lyrics: player.hasLyrics, playing: player.playing && !player.waiting)
  }

  var body: some View {
    let presented = library.presentation(.pulse)
    @Bindable var player = player
    let status = player.showPulse ? player.pulseStyle.title : "律动已关闭"
    Glyph("waveform", "沉浸播放样式 · " + status, Design.listeningToolSize) {
      presented.wrappedValue.toggle()
    }
    .foregroundStyle(presented.wrappedValue ? accent : Design.listeningToolColor)
    .popover(isPresented: presented, arrowEdge: .bottom) {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("音乐律动").font(.headline)
          Spacer()
          Toggle("播放时显示音乐律动", isOn: $player.showPulse).labelsHidden().toggleStyle(.switch)
        }
        PulseStylePicker().labelsHidden().tint(Color.accentColor)
        Text(hint).font(.callout).foregroundStyle(Color.primary.opacity(0.76))
      }.frame(width: 216, alignment: .leading).padding(16)
    }
  }
}
