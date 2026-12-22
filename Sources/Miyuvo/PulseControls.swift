import SwiftUI

enum PulseStyle: String, CaseIterable {
  case columns, spatial, strings, minimal

  var title: String {
    switch self {
    case .columns: "光柱"
    case .spatial: "立体"
    case .strings: "琴弦"
    case .minimal: "极简"
    }
  }

  func description(playing: Bool) -> String {
    switch self {
    case .columns: playing ? "黑胶缓缓转动，光柱随音乐起落" : "播放后，黑胶转动，光柱随音乐起落"
    case .spatial: playing ? "光柱随左右声道起落，倒影在水面荡开" : "播放后，立体光柱与水波随音乐律动"
    case .strings: playing ? "黑胶缓缓转动，琴弦随音乐舒展" : "播放后，黑胶转动，琴弦随音乐舒展"
    case .minimal: playing ? "黑胶缓缓转动，隐藏频谱" : "播放后，黑胶转动，隐藏频谱"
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
    if reduce { return "系统已开启「减少动态效果」" }
    if player.current?.live == true { return "直播期间画面保持静止" }
    return player.pulseStyle.description(playing: player.playing && !player.waiting)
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
        if !player.usesWater {
          Divider()
          HStack {
            Text("显示唱臂")
            Spacer()
            Toggle("显示唱臂", isOn: $player.showTonearm).labelsHidden().toggleStyle(.switch)
          }
        }
      }.frame(width: 240, alignment: .leading).padding(16)
    }
  }
}
