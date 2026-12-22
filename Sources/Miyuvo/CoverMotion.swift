import SwiftUI

extension Player {
  var usesWater: Bool { showPulse && pulseStyle == .spatial }

  func motionAllowed(reduce: Bool) -> Bool {
    showPulse && visualsVisible && !reduce && current?.live == false
  }

  func motionActive(reduce: Bool) -> Bool {
    motionAllowed(reduce: reduce) && playing && !waiting && failure == nil
  }
}

// The player, labels and controls never invalidate at the animation frame rate.
private struct AudioCanvas: View {
  @Environment(Player.self) var player
  @Environment(\.accessibilityReduceMotion) var reduce
  var draw: (inout GraphicsContext, CGSize, PulseFrame) -> Void

  var body: some View {
    let active = player.motionActive(reduce: reduce)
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

private struct CoverMotion: View {
  let palette: CoverPalette
  let side: CGFloat
  var body: some View {
    AudioCanvas { context, size, sample in
      let levels = sample.levels
      let travel = sample.travel
      let energy = CGFloat(levels.sum()) / 32
      guard energy > 0.001, side > 0 else { return }
      let center = size.height / 2
      let strength = min(1, energy * 5)
      // Two soft pools of reflected colour slide along opposite edges.
      let radius = side * 0.51 + 3
      let drift = CGFloat(travel * 1.85)
      for sign: CGFloat in [-1, 1] {
        let color = sign < 0 ? palette.ink : palette.light
        let glow = color.opacity(0.67 * strength * (0.54 + 0.60 * energy))
        let x = size.width / 2 + sign * side * 0.24 * cos(drift)
        let y = center + sign * side * 0.22 * sin(drift)
        let fill = GraphicsContext.Shading.radialGradient(
          Gradient(colors: [glow, glow.opacity(0.72), glow.opacity(0.24), color.opacity(0)]),
          center: CGPoint(x: x, y: y),
          startRadius: side * 0.23, endRadius: radius)
        context.fill(Path(CGRect(origin: .zero, size: size)), with: fill)
      }
    }
  }
}

extension PulseFrame {
  // Bass meets in the middle. Each channel keeps every band, even beside lyrics.
  func column(_ index: Int) -> CGFloat {
    CGFloat(index < 16 ? left[15 - index] : right[index - 16])
  }
}

struct RecordSpectrum: View {
  let palette: CoverPalette
  let style: PulseStyle
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let dark = scheme == .dark
    AudioCanvas { context, size, sample in
      switch style {
      case .columns: drawColumns(in: &context, size: size, sample: sample, dark: dark)
      case .strings: drawStrings(in: &context, size: size, sample: sample, dark: dark)
      case .minimal, .spatial: break
      }
    }
  }

  private func drawColumns(
    in context: inout GraphicsContext, size: CGSize, sample: PulseFrame, dark: Bool
  ) {
    let step = size.width / 32
    let width = min(6, step * 0.44)
    let base = size.height * 0.78
    guard step > 0, base > width else { return }
    let tint = dark ? palette.light : palette.ink
    let glow = Gradient(colors: [tint, tint.opacity(0.38), tint.opacity(0)])
    let gradient = Gradient(stops: [
      .init(color: .white.opacity(dark ? 0.98 : 0.82), location: 0),
      .init(color: tint, location: dark ? 0.24 : 0.12),
      .init(color: tint.opacity(0.74), location: 0.65),
      .init(color: tint.opacity(0.35), location: 1),
    ])
    let reflection = Gradient(colors: [tint.opacity(0.32), tint.opacity(0)])
    for i in 0..<32 {
      let level = sample.column(i)
      guard level > 0.005 else { continue }
      let x = (CGFloat(i) + 0.5) * step
      let edge = abs(2 * x / size.width - 1)
      let taper = 1 - 0.45 * edge * edge
      let height = width + (base - width - step * 0.58) * level * taper
      let tip = CGPoint(x: x, y: base - height)
      let foot = CGPoint(x: x, y: base)
      let alpha = min(1, level * 5) * taper
      let radius = step * 1.6
      context.opacity = alpha * (dark ? 0.42 : 0.26)
      context.fill(
        Path(CGRect(x: x - radius, y: tip.y - radius, width: 2 * radius, height: 2 * radius)),
        with: .radialGradient(glow, center: tip, startRadius: 0, endRadius: radius))
      context.opacity = alpha * (dark ? 0.96 : 0.88)
      let shaft = CGRect(x: x - width / 2, y: tip.y, width: width, height: height)
      context.fill(
        Path(roundedRect: shaft, cornerRadius: width / 2),
        with: .linearGradient(gradient, startPoint: tip, endPoint: foot))
      let tail = CGRect(
        x: shaft.minX, y: base + width * 0.34, width: width, height: height * 0.25)
      context.fill(
        Path(roundedRect: tail, cornerRadius: width / 2),
        with: .linearGradient(reflection, startPoint: foot, endPoint: CGPoint(x: x, y: tail.maxY)))
    }
  }

  // Both strings share a pair of fixed endpoints. The sound drives the
  // tension and phase, so a silent passage never generates its own wave.
  private func drawStrings(
    in context: inout GraphicsContext, size: CGSize, sample: PulseFrame, dark: Bool
  ) {
    let energy = CGFloat(sample.levels.sum()) / 32
    guard energy > 0.001 else { return }
    let gain = min(1, energy * 5)
    let phase = sample.travel * 3.4
    let middle = size.height * 0.54
    let reach = size.height * 0.42
    let color = dark ? palette.light : palette.ink
    let fade = Gradient(stops: [
      .init(color: color.opacity(0), location: 0),
      .init(color: color, location: 0.21),
      .init(color: dark ? .white : palette.light, location: 0.49),
      .init(color: color, location: 0.79),
      .init(color: color.opacity(0), location: 1),
    ])
    let tint = GraphicsContext.Shading.linearGradient(
      fade, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
    let left = min(1, CGFloat(sample.left.max()) * 0.84 + energy)
    let right = min(1, CGFloat(sample.right.max()) * 0.84 + energy)
    for line in 0...16 {
      let fraction = CGFloat(line) / 16
      let spread = fraction * 2 - 1
      let recent = CGFloat(sample.levels[line])
      let angle = phase + spread * 1.25
      let crest = 0.5 + 0.07 * cos(angle * 0.73)
      let bridge = 0.32 * sin(angle * 1.14)
      let lift = 0.76 * cos(angle) + 0.32 * spread
      let dip = 0.76 * sin(angle + 1.1) - 0.32 * spread
      let tension = 0.80 + 0.20 * recent
      func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: size.width * x, y: middle + reach * y * tension)
      }
      var path = Path()
      path.move(to: point(0, 0))
      path.addCurve(
        to: point(crest, bridge),
        control1: point(0.18, 0.28 * spread - lift * left),
        control2: point(crest - 0.16, bridge + dip * left))
      path.addCurve(
        to: point(1, 0),
        control1: point(crest + 0.16, bridge - dip * left),
        control2: point(0.82, 0.26 * spread + lift * right))
      let edge = line == 0 || line == 16
      context.opacity = gain * (edge ? 0.78 : 0.18 + 0.22 * fraction)
      context.stroke(path, with: tint, lineWidth: edge ? 1.25 : 0.75)
    }
  }
}
