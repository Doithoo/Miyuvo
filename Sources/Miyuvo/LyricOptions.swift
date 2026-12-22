import SwiftUI

enum LyricAlignment: String, Codable, CaseIterable {
  case left, center, right

  var frame: Alignment {
    switch self {
    case .left: .leading
    case .center: .center
    case .right: .trailing
    }
  }

  var text: TextAlignment {
    switch self {
    case .left: .leading
    case .center: .center
    case .right: .trailing
    }
  }
}

struct LyricOptions: Codable, Equatable {
  var translation = true
  var size = 1.0
  // Older preferences omit this key, as do new ones using the default.
  private var savedAlignment: LyricAlignment?
  var alignment: LyricAlignment {
    get { savedAlignment ?? .left }
    set { savedAlignment = newValue == .left ? nil : newValue }
  }
  var locked = false
  var hidePaused = false
  var opacity = 0.55
  var menu = false
  static let offsetLimit = 30.0
  private var offsets = [String: Double]()
  subscript(_ id: String) -> Double {
    get { offsets[id] ?? 0 }
    set {
      let value = min(Self.offsetLimit, max(-Self.offsetLimit, (newValue * 10).rounded() / 10))
      offsets[id] = value == 0 ? nil : value
    }
  }
}
extension Line {
  // Suppress only known placeholders and credits accompanying them.
  // Read every language at a timestamp so a real translated lyric is never lost.
  static func hasLyrics(_ lines: [Line]) -> Bool {
    guard !lines.isEmpty else { return false }
    let placeholders = ["纯音乐请欣赏", "純音樂請欣賞", "纯音乐", "純音樂", "instrumental", "instrumentalversion"]
    let credits = ["作曲", "编曲", "編曲", "作词", "作詞", "制作人", "製作人", "演奏", "composer", "arranger"]
    var instrumental = false
    for line in lines {
      for part in line.text.split(whereSeparator: \.isNewline) {
        let words = part.lowercased().filter { $0.isLetter || $0.isNumber }
        if placeholders.contains(words) {
          instrumental = true
          continue
        }
        if let colon = part.firstIndex(where: { $0 == ":" || $0 == "：" }),
          credits.contains(part[..<colon].trimmingCharacters(in: .whitespaces).lowercased())
        {
          continue
        }
        return true
      }
    }
    return !instrumental
  }

  var original: String { String(text.prefix { !$0.isNewline }) }
  var translation: String { String(text.dropFirst(original.count).drop(while: { $0.isNewline })) }
}
extension Player {
  var delay: Double {
    get { current.map { words[$0.id] } ?? 0 }
    set { if let song = current { words[song.id] = newValue } }
  }
  var activeLine: Int? { hasLyrics ? Line.active(lyrics, at: progress.elapsed - delay) : nil }
}
extension LyricOptions {
  static func timingLabel(_ delay: Double) -> String {
    if delay == 0 { return "0.0 秒" }
    return (delay > 0 ? "延后 " : "提前 ") + String(format: "%.1f 秒", abs(delay))
  }
}

private struct LyricButtonStyle: ButtonStyle {
  var width: CGFloat = 88
  var reset = false

  func makeBody(configuration: Configuration) -> some View {
    LabelView(configuration: configuration, width: width, reset: reset)
  }

  private struct LabelView: View {
    let configuration: ButtonStyleConfiguration
    let width: CGFloat
    let reset: Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false

    private var fill: Color {
      guard enabled else { return .clear }
      let color = reset ? Color.accentColor : Color.primary
      if configuration.isPressed { return color.opacity(0.20) }
      if hover { return color.opacity(0.13) }
      return reset ? .clear : color.opacity(0.075)
    }

    var body: some View {
      configuration.label
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(
          enabled ? (reset ? Color.accentColor : Color.primary) : Color.primary.opacity(0.35)
        )
        .frame(width: width, height: 28)
        .background(fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
  }
}

struct LyricTiming: View {
  @Environment(Player.self) var player
  var body: some View {
    HStack(spacing: 8) {
      Button {
        player.delay -= 0.1
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
            .accessibilityHidden(true)
          Text("提前 0.1 秒")
        }
      }.disabled(player.delay <= -LyricOptions.offsetLimit)
      Button {
        player.delay += 0.1
      } label: {
        HStack(spacing: 4) {
          Text("延后 0.1 秒")
          Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
            .accessibilityHidden(true)
        }
      }.disabled(player.delay >= LyricOptions.offsetLimit)
      Button("重置") { player.delay = 0 }
        .buttonStyle(LyricButtonStyle(width: 46, reset: true))
        .disabled(player.delay == 0)
    }
    .buttonStyle(LyricButtonStyle())
    .disabled(player.current == nil)
  }
}

private struct LyricSizePicker: View {
  @Environment(Player.self) private var player

  var body: some View {
    @Bindable var player = player
    Picker("字号", selection: $player.words.size) {
      Text("小").tag(0.85)
      Text("标准").tag(1.0)
      Text("大").tag(1.18)
      Text("更大").tag(1.35)
    }.pickerStyle(.segmented)
  }
}

private struct LyricAlignmentPicker: View {
  @Environment(Player.self) private var player

  var body: some View {
    @Bindable var player = player
    Picker("对齐", selection: $player.words.alignment) {
      Text("左对齐").tag(LyricAlignment.left)
      Text("居中").tag(LyricAlignment.center)
      Text("右对齐").tag(LyricAlignment.right)
    }.pickerStyle(.segmented)
  }
}

struct LyricControls: View {
  @Environment(Player.self) private var player
  @Environment(Library.self) private var library
  private var presented: Binding<Bool> { library.presentation(.lyrics) }
  @Environment(\.activeAccent) private var accent

  var body: some View {
    Glyph(Design.lyricsSymbol, "歌词设置", Design.listeningToolSize, weight: .regular) {
      presented.wrappedValue.toggle()
    }
    .foregroundStyle(presented.wrappedValue ? accent : Design.listeningToolColor)
    .popover(isPresented: presented, arrowEdge: .bottom) { options }
    .onDisappear { presented.wrappedValue = false }
  }

  private var options: some View {
    @Bindable var player = player
    return VStack(alignment: .leading, spacing: 14) {
      LyricSizePicker()
      LyricAlignmentPicker()
      if player.lyrics.contains(where: { !$0.translation.isEmpty }) {
        HStack {
          Text("显示译文").accessibilityHidden(true)
          Spacer()
          Toggle("显示译文", isOn: $player.words.translation).labelsHidden().toggleStyle(.switch)
        }
      } else {
        Text("本曲暂无译文").foregroundStyle(.secondary)
      }
      Divider()
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text("本曲时间校准")
          Spacer()
          Text(LyricOptions.timingLabel(player.delay)).monospacedDigit()
            .foregroundStyle(
              player.delay == 0 ? Color(nsColor: .secondaryLabelColor) : Color.primary)
        }
        LyricTiming()
      }
      Divider()
      HStack(spacing: 8) {
        Text("导出歌词")
        Spacer()
        ForEach(LyricExport.Format.allCases, id: \.self) { format in
          Button(format == .lrc ? "同步 LRC" : "文本 TXT") {
            presented.wrappedValue = false
            player.exportLyrics(format)
          }
          .controlHint("导出" + format.title)
        }
      }.buttonStyle(LyricButtonStyle(width: 74))
    }
    .frame(width: 238, alignment: .leading)
    .padding(16)
  }
}

struct LyricSettings: View {
  @AppStorage("translationRatio") var ratio = 0.72
  @Environment(Player.self) var player
  @AppStorage("showStatusPlayer") var show = true
  var body: some View {
    @Bindable var player = player
    Form {
      Section("通用歌词") {
        Toggle("显示同一时间的译文", isOn: $player.words.translation).setting(.translation)
        LyricSizePicker().setting(.size)
        LabeledContent("当前歌曲校准") {
          Text(LyricOptions.timingLabel(player.delay)).monospacedDigit()
            .foregroundStyle(
              player.delay == 0 ? Color(nsColor: .secondaryLabelColor) : Color.primary)
          LyricTiming()
        }.setting(.timing)
        Text("字号和译文开关同时用于沉浸页和桌面歌词。校准时间按歌曲保存。").font(.callout).foregroundStyle(.secondary)
      }
      Section("沉浸页") {
        LyricAlignmentPicker().setting(.alignment)
        LabeledContent("译文字号") {
          Slider(value: $ratio, in: 0.55...1, step: 0.05).frame(width: 130)
          Text(ratio.formatted(.percent)).monospacedDigit()
        }.setting(.ratio)
      }
      Section("桌面歌词") {
        Toggle(
          "显示桌面歌词",
          isOn: Binding(
            get: { player.panels.lyricsVisible },
            set: { if $0 != player.panels.lyricsVisible { player.panels.toggleLyrics(player) } })
        ).setting(.desktop)
        Toggle("锁定并允许鼠标穿透", isOn: $player.words.locked).setting(.locked)
        Toggle("暂停时隐藏", isOn: $player.words.hidePaused).setting(.hidePaused)
        Slider(value: $player.words.opacity, in: 0...0.9) { Text("背景不透明度") }.setting(.opacity)
        Text("桌面歌词始终居中，译文字号固定。").font(.callout).foregroundStyle(.secondary)
      }
      Section("菜单栏") {
        Toggle("显示当前歌词", isOn: $player.words.menu).onChange(of: player.words.menu) { _, value in
          if value { show = true }
        }.setting(.statusLyric)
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
      Image(nsImage: Self.monogram).renderingMode(.template).accessibilityLabel("Miyuvo")
    }
  }

  // Two note stems joined by the rising M beam from the app icon.
  static let monogram: NSImage = {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
      NSColor.black.set()
      let beam = NSBezierPath()
      beam.lineWidth = 2.2
      beam.lineCapStyle = .round
      beam.lineJoinStyle = .round
      beam.move(to: NSPoint(x: 5.8, y: 4))
      beam.line(to: NSPoint(x: 5.8, y: 13.6))
      beam.curve(
        to: NSPoint(x: 10.2, y: 9.5), controlPoint1: NSPoint(x: 7.3, y: 13.6),
        controlPoint2: NSPoint(x: 8.9, y: 9.5))
      beam.curve(
        to: NSPoint(x: 16, y: 16), controlPoint1: NSPoint(x: 11.9, y: 9.5),
        controlPoint2: NSPoint(x: 14.5, y: 16))
      beam.line(to: NSPoint(x: 16, y: 6.4))
      beam.stroke()
      for center in [NSPoint(x: 3.7, y: 3.4), NSPoint(x: 13.9, y: 5.8)] {
        let head = NSBezierPath(ovalIn: NSRect(x: -3.3, y: -2.3, width: 6.6, height: 4.6))
        var transform = AffineTransform()
        transform.translate(x: center.x, y: center.y)
        transform.rotate(byDegrees: 21)
        head.transform(using: transform)
        head.fill()
      }
      return true
    }
    image.isTemplate = true
    return image
  }()
}
