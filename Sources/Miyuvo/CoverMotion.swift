import SwiftUI

// The player, labels and controls never invalidate at the animation frame rate.
private struct AudioCanvas: View {
  @Environment(Player.self) var player
  @Environment(\.accessibilityReduceMotion) var reduce
  var draw: (inout GraphicsContext, CGSize, PulseFrame) -> Void

  var body: some View {
    let active =
      player.showPulse && player.visualsVisible && !reduce && player.playing && !player.waiting
      && player.current?.live == false
    Group {
      if active {
        let pulse = player.pulse
        TimelineView(.animation(minimumInterval: 1.0 / 24)) { _ in
          let sample = pulse.frame()
          Canvas { context, size in
            draw(&context, size, sample)
          }
        }.id(player.current?.id).transition(.opacity)
      }
    }.animation(reduce ? nil : .easeInOut(duration: 0.35), value: player.current?.id).animation(
      reduce ? nil : .easeOut(duration: 0.32), value: active
    )
    .allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct PlayingMark: View {
  @Environment(Player.self) private var player
  @Environment(\.accessibilityReduceMotion) private var reduce
  let tint: Color
  var body: some View {
    if reduce || !player.showPulse || player.current?.live != false {
      Image(systemName: "speaker.wave.2.fill").foregroundStyle(tint)
    } else {
      AudioCanvas { context, size, sample in
        for i in 0..<4 {
          let start = i * 4
          var peak: Float = 0
          for band in start..<(start + 4) {
            peak = max(peak, sample.left[band], sample.right[band])
          }
          let height = 3 + CGFloat(peak) * 13
          let rect = CGRect(
            x: 1 + 4 * CGFloat(i), y: (size.height - height) / 2, width: 2.4, height: height)
          context.fill(Path(roundedRect: rect, cornerRadius: 1.2), with: .color(tint))
        }
      }
    }
  }
}

struct PlayingCover: View {
  let art: String
  let side: CGFloat
  var seed = ""
  @State private var palette = CoverPalette()
  var body: some View {
    Cover(art, side / 6, seed: seed).frame(width: side, height: side)
      .background {
        CoverMotion(palette: palette, side: side)
          .frame(width: side + 30, height: side + 30)
      }.task(id: art) {
        let image = await Cover.load(art)
        if !Task.isCancelled { palette = CoverPalette(image) }
      }
  }
}

enum PulseStyle: String {
  case columns, strings, minimal
}

struct CoverMotion: View {
  @Environment(\.colorScheme) private var scheme
  let palette: CoverPalette
  let side: CGFloat
  @AppStorage("pulseStyle") private var style = PulseStyle.columns
  var lyricSpan: CGFloat?
  var body: some View {
    let dark = scheme == .dark
    AudioCanvas { context, size, sample in
      let levels = sample.levels
      let travel = sample.travel
      let energy = CGFloat(levels.sum()) / 32
      guard energy > 0.001, side > 0 else { return }
      let small = side < 100
      let span = (size.width - side) / 2
      let center = size.height / 2
      let strength = min(1, energy * 5)
      // Two soft pools of reflected colour slide along opposite edges.
      let radius = small ? side * 0.51 + 3 : min(side * 0.58, size.width * 0.49)
      let gain = small ? 0.67 : dark ? 0.54 : 0.37
      let drift = CGFloat(travel * 1.85)
      for sign: CGFloat in [-1, 1] {
        let color = sign < 0 ? palette.ink : palette.light
        let glow = color.opacity(gain * strength * (0.54 + 0.60 * energy))
        let x = size.width / 2 + sign * side * (small ? 0.24 : 0.22) * cos(drift)
        let y = center + sign * side * 0.22 * sin(drift)
        let fill = GraphicsContext.Shading.radialGradient(
          Gradient(colors: [glow, glow.opacity(0.72), glow.opacity(0.24), color.opacity(0)]),
          center: CGPoint(x: x, y: y),
          startRadius: side * 0.23, endRadius: radius)
        context.fill(Path(CGRect(origin: .zero, size: size)), with: fill)
      }
      guard !small, span > 0 else { return }
      if style == .columns {
        LightColumns(palette: palette, dark: dark, lyricSpan: lyricSpan)
          .draw(in: &context, size: size, side: side, sample: sample)
        return
      }
      guard lyricSpan == nil else { return }
      for right in [false, true] {
        let start = right ? size.width : 0
        let direction: CGFloat = right ? -1 : 1
        let phase = travel * 1.35 + (right ? 2.2 : 0)
        let index = right ? 0 : 6
        let note = CGFloat(
          (levels[index] + levels[index + 3] + levels[index + 6] + levels[index + 9]) / 4)
        let amplitude = min(side * 0.33, span * 0.54) * (0.46 + energy * 0.67)
        let fold = 0.54 + 0.09 * sin(phase * 0.71)
        let tilt = sin(phase) * 0.62
        let lift = cos(phase * 0.82) * 0.62
        let count = 19
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
          CGPoint(x: start + direction * span * x, y: center + direction * amplitude * y)
        }
        let highlight = dark ? Color.white : palette.light
        let shading = GraphicsContext.Shading.linearGradient(
          Gradient(colors: [palette.ink.opacity(0), palette.ink, highlight, palette.ink]),
          startPoint: point(0, 0), endPoint: point(1, 0))
        for i in 0...count {
          let f = CGFloat(i) / CGFloat(count)
          let spread = f * 2 - 1
          var path = Path()
          path.move(to: point(0, lift * 0.7 - spread * 0.56))
          path.addCurve(
            to: point(1.05, tilt + spread * (0.97 + note * 0.38)),
            control1: point(fold * 0.60, -1.1 - spread * 0.27 + tilt),
            control2: point(fold * 1.1, 1.2 - lift - spread * 1.51))
          let edge = i == count
          context.opacity = strength * (edge ? 0.64 : 0.14 + 0.26 * f)
          context.stroke(path, with: shading, lineWidth: edge ? 1.1 : 0.65)
        }
      }
    }
  }
}

private struct LightColumns {
  let palette: CoverPalette
  let dark: Bool
  let lyricSpan: CGFloat?

  func draw(in context: inout GraphicsContext, size: CGSize, side: CGFloat, sample: PulseFrame) {
    let compact = lyricSpan != nil
    let span = min((size.width - side) / 2, lyricSpan ?? side * 0.92)
    guard span >= 24 else { return }
    let count = min(16, max(4, Int(span / (compact ? 8 : 12))))
    let step = span / CGFloat(count + 1)
    let width = min(compact ? 3.5 : 7, step * 0.39)
    let reach = min(side * 0.43, span * (compact ? 1.24 : 0.8))
    let baseline = size.height / 2 + reach * 0.22
    let tint = dark ? palette.light : palette.ink
    let cap = dark ? Color.white : Color.white.opacity(0.85)
    let gradient = Gradient(stops: [
      .init(color: cap, location: 0),
      .init(color: tint, location: dark ? 0.27 : 0.11),
      .init(color: tint.opacity(0.65), location: 0.61),
      .init(color: tint.opacity(0.14), location: 1),
    ])
    let glow = Gradient(colors: [tint, tint.opacity(0.32), tint.opacity(0)])
    let reflection = Gradient(colors: [tint.opacity(0.34), tint.opacity(0.10), tint.opacity(0)])
    for sign: CGFloat in [-1, 1] {
      let bands = sign < 0 ? sample.left : sample.right
      for i in 0..<count {
        // Fold adjacent bands together when the space beside the lyrics is narrow.
        var peak: Float = 0
        for index in (i * 16 / count)..<((i + 1) * 16 / count) {
          peak = max(peak, bands[index])
        }
        guard peak > 0.005 else { continue }
        let position = (CGFloat(i) + 0.5) / CGFloat(count)
        let taper = sin(.pi * (0.14 + position * 0.86))
        let level = CGFloat(peak)
        let height = width + reach * taper * pow(level, 1.46)
        let x = size.width / 2 + sign * (side / 2 + step * CGFloat(i + 1))
        let tip = CGPoint(x: x, y: baseline - height)
        let foot = CGPoint(x: x, y: baseline)
        let alpha = min(1, level * 4) * (0.2 + 0.8 * taper) * (compact ? 0.74 : 1)
        let radius = step * 1.8
        context.opacity = alpha * (dark ? 0.42 : 0.26)
        context.fill(
          Path(CGRect(x: x - radius, y: tip.y - radius, width: 2 * radius, height: 2 * radius)),
          with: .radialGradient(
            glow, center: tip, startRadius: 0, endRadius: radius))
        context.opacity = alpha * (dark ? 0.96 : 0.86)
        let shaft = CGRect(x: x - width / 2, y: tip.y, width: width, height: height)
        context.fill(
          Path(roundedRect: shaft, cornerRadius: width / 2),
          with: .linearGradient(gradient, startPoint: tip, endPoint: foot))
        let tail = CGRect(
          x: shaft.minX, y: baseline + width * 0.4, width: width, height: height * 0.56)
        context.fill(
          Path(roundedRect: tail, cornerRadius: width / 2),
          with: .linearGradient(reflection, startPoint: foot, endPoint: CGPoint(x: x, y: tail.maxY))
        )
      }
    }
  }
}
