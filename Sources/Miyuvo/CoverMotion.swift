import SwiftUI

// The player, labels and controls never invalidate at the animation frame rate.
private struct AudioCanvas: View {
  @Environment(Player.self) var player
  @Environment(\.accessibilityReduceMotion) var reduce
  var draw: (inout GraphicsContext, CGSize, SIMD32<Float>, Double) -> Void

  var body: some View {
    let active =
      player.showPulse && !reduce && player.playing && !player.waiting
      && player.current?.live == false
    Group {
      if active {
        let pulse = player.pulse
        TimelineView(.animation(minimumInterval: 1.0 / 24)) { _ in
          let sample = pulse.frame()
          Canvas { context, size in
            draw(&context, size, sample.levels, sample.travel)
          }
        }
      }
    }.animation(reduce ? nil : .easeOut(duration: 0.32), value: active)
      .allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct PlayingMark: View {
  @Environment(Player.self) private var player
  @Environment(\.accessibilityReduceMotion) private var reduce
  let tint: Color
  var body: some View {
    if !player.playing || player.waiting || reduce || !player.showPulse
      || player.current?.live != false
    {
      Image(systemName: player.playing ? "speaker.wave.2.fill" : "pause.fill").foregroundStyle(tint)
    } else {
      AudioCanvas { context, size, levels, _ in
        for i in 0..<4 {
          let height = 3 + CGFloat(levels[(3 - i) * 4]) * (i == 0 || i == 3 ? 8 : 13)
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
  @State private var palette = CoverPalette()
  var body: some View {
    Cover(art, side / 6).frame(width: side, height: side)
      .background {
        CoverMotion(palette: palette, side: side)
          .frame(width: side + 30, height: side + 30)
      }.task(id: art) {
        let image = await Cover.load(art)
        if !Task.isCancelled { palette = CoverPalette(image) }
      }
  }
}

// Keep the contours outside the artwork. One end travels slowly with the phrase,
// the inner fold follows shorter notes. The two sides use different delays.
struct CoverMotion: View {
  @Environment(\.colorScheme) private var scheme
  let palette: CoverPalette
  let side: CGFloat
  var strings = false
  var body: some View {
    let dark = scheme == .dark
    AudioCanvas { context, size, levels, travel in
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
      guard strings, span > 0 else { return }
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
