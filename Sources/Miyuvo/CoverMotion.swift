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
private struct AudioMotion<Content: View>: View {
  @Environment(Player.self) var player
  @Environment(\.accessibilityReduceMotion) var reduce
  @Environment(\.isEnabled) private var enabled
  @ViewBuilder var content: (PlaybackPulse) -> Content

  var body: some View {
    let active = enabled && player.motionActive(reduce: reduce)
    Group {
      if active {
        content(player.pulse).id(player.current?.id).transition(.opacity)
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
      AudioMotion { pulse in PulseMeter(style: .mark(tint), pulse: pulse) }
    }
  }
}

struct PlayingCover: View {
  @Environment(\.displayScale) private var scale
  let art: String
  let side: CGFloat
  var seed = ""
  @State private var palette = CoverPalette()
  var body: some View {
    Cover(art, side / 6, seed: seed).frame(width: side, height: side)
      .background {
        AudioMotion { pulse in
          PulseMeter(style: .halo(palette.ink, palette.light, side), pulse: pulse)
        }.frame(width: side + 30, height: side + 30)
      }.task(id: art) {
        let image = await Cover.load(art, pixels: Cover.pixels(for: side, scale: scale))
        if !Task.isCancelled { palette = CoverPalette(image) }
      }
  }
}

// A small, fixed set of layers handles the meters independently of SwiftUI layout.
// Only geometry and opacity change per frame. Color and gradient stops are reused.
private struct PulseMeter: NSViewRepresentable {
  enum Style: Equatable {
    case mark(Color)
    case halo(Color, Color, CGFloat)
    case columns(Color, Bool)
  }
  let style: Style
  let pulse: PlaybackPulse

  func makeNSView(context: Context) -> Meter { Meter() }
  func updateNSView(_ view: Meter, context: Context) {
    view.configure(style, pulse: pulse)
  }
  static func dismantleNSView(_ view: Meter, coordinator: ()) { view.stop() }

  final class Meter: NSView {
    private var style: Style?
    private var pulse: PlaybackPulse?
    private var parts = [CAGradientLayer]()
    private var timer: Timer?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      stop()
      guard window != nil else { return }
      let timer = Timer(timeInterval: 1.0 / 24, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated { self?.tick() }
      }
      timer.tolerance = 0.003
      RunLoop.main.add(timer, forMode: .common)
      self.timer = timer
    }

    func stop() {
      timer?.invalidate()
      timer = nil
    }

    override func layout() {
      super.layout()
      tick()
    }

    func configure(_ style: Style, pulse: PlaybackPulse) {
      self.pulse = pulse
      guard style != self.style else { return }
      self.style = style
      wantsLayer = true
      parts.forEach { $0.removeFromSuperlayer() }
      parts.removeAll(keepingCapacity: true)
      func add(_ colors: [CGColor], radial: Bool = false) -> CAGradientLayer {
        let part = CAGradientLayer()
        if radial {
          part.type = .radial
          part.startPoint = CGPoint(x: 0.5, y: 0.5)
          part.endPoint = CGPoint(x: 1, y: 1)
        } else {
          part.startPoint = CGPoint(x: 0.5, y: 1)
          part.endPoint = CGPoint(x: 0.5, y: 0)
        }
        part.colors = colors
        layer?.addSublayer(part)
        parts.append(part)
        return part
      }
      switch style {
      case .mark(let tint):
        let ink = NSColor(tint).cgColor
        for _ in 0..<4 { add([ink, ink]).cornerRadius = 1.2 }
      case .halo(let a, let b, let side):
        let inner = side * 0.23 / (side * 0.51 + 3)
        for color in [a, b] {
          let stops = [1.0, 0.72, 0.24, 0].map { NSColor(color).withAlphaComponent($0).cgColor }
          let pool = add(stops, radial: true)
          pool.locations = (0...3).map { NSNumber(value: inner + (1 - inner) * Double($0) / 3) }
        }
      case .columns(let color, let dark):
        let ink = NSColor(color)
        func tint(_ alpha: CGFloat) -> CGColor { ink.withAlphaComponent(alpha).cgColor }
        let tip = NSColor.white.withAlphaComponent(dark ? 0.98 : 0.82).cgColor
        for _ in 0..<32 {
          _ = add([tint(1), tint(0.38), tint(0)], radial: true)
          add([tip, tint(1), tint(0.74), tint(0.35)]).locations = [0, dark ? 0.24 : 0.12, 0.65, 1]
          _ = add([tint(0.32), tint(0)])
        }
      }
      tick()
    }

    private func tick() {
      guard let style, let pulse, window != nil, !visibleRect.isEmpty else { return }
      let frame = pulse.frame()
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      defer { CATransaction.commit() }
      switch style {
      case .mark:
        for i in 0..<4 {
          var peak: Float = 0
          for band in (4 * i)..<(4 * i + 4) {
            peak = max(peak, frame.left[band], frame.right[band])
          }
          let h = 3 + CGFloat(peak) * 13
          parts[i].frame = CGRect(
            x: 1 + 4 * CGFloat(i), y: bounds.midY - h / 2, width: 2.4, height: h)
        }
      case .halo(_, _, let side):
        let energy = CGFloat(frame.levels.sum()) / 32
        let radius = side * 0.51 + 3
        let drift = CGFloat(frame.travel * 1.85)
        for (i, pool) in parts.enumerated() {
          let sign: CGFloat = i == 0 ? -1 : 1
          pool.opacity = Float(0.67 * min(1, energy * 5) * (0.54 + 0.60 * energy))
          pool.frame = CGRect(
            x: bounds.midX + sign * side * 0.24 * cos(drift) - radius,
            y: bounds.midY - sign * side * 0.22 * sin(drift) - radius,
            width: 2 * radius, height: 2 * radius)
        }
      case .columns(_, let dark):
        updateColumns(frame, dark: dark)
      }
    }

    private func updateColumns(_ sample: PulseFrame, dark: Bool) {
      let step = bounds.width / 32
      let width = min(6, step * 0.44)
      let base = bounds.height * 0.22
      let radius = step * 1.6
      for i in 0..<32 {
        let level = sample.column(i)
        let x = (CGFloat(i) + 0.5) * step
        let edge = abs(2 * x / bounds.width - 1)
        let taper = 1 - 0.45 * edge * edge
        let h = width + max(0, bounds.height - base - width - step * 0.58) * level * taper
        let alpha = level > 0.005 ? Float(min(1, level * 5) * taper) : 0
        let glow = parts[3 * i]
        let shaft = parts[3 * i + 1]
        let tail = parts[3 * i + 2]
        glow.opacity = alpha * (dark ? 0.42 : 0.26)
        shaft.opacity = alpha * (dark ? 0.96 : 0.88)
        tail.opacity = shaft.opacity
        guard alpha > 0 else { continue }
        glow.frame = CGRect(
          x: x - radius, y: base + h - radius, width: 2 * radius, height: 2 * radius)
        shaft.cornerRadius = width / 2
        shaft.frame = CGRect(x: x - width / 2, y: base, width: width, height: h)
        tail.cornerRadius = min(width / 2, h / 8)
        tail.frame = CGRect(
          x: x - width / 2, y: base - width * 0.34 - h / 4, width: width, height: h / 4)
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
    AudioMotion { pulse in
      switch style {
      case .columns:
        PulseMeter(style: .columns(dark ? palette.light : palette.ink, dark), pulse: pulse)
      case .strings:
        TimelineView(.animation(minimumInterval: 1.0 / 24)) { _ in
          let sample = pulse.frame()
          Canvas { context, size in
            drawStrings(in: &context, size: size, sample: sample, dark: dark)
          }
        }
      case .minimal, .spatial: EmptyView()
      }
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
