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
