import SwiftUI

// Keep track controls anchored while switching styles or loading lyrics.
struct VinylLayout {
  let diameter: CGFloat
  let gap: CGFloat
  let spectrum: CGSize
  let height: CGFloat
  let top: CGFloat
  let soloOffset: CGFloat

  init(_ layout: ListeningLayout) {
    let width = layout.cover
    height = width + layout.artworkPadding
    // Shrink more in wide windows, keeping the label readable in the mini layout.
    diameter = floor(min(316, width * 0.67, width * 0.535 + 30))
    top = floor(max(-8, width * 0.293 - diameter / 2))
    soloOffset = floor(width * 0.40 - diameter / 2) - top
    gap = width * 0.11
    spectrum = CGSize(
      width: min(layout.controls * 0.96, width * 0.99),
      height: min(145, width * 0.28))
  }
}

// Only the label coasts briefly when paused. The transport stops immediately.
struct VinylRotation {
  private var accumulated = 0.0
  private var start: TimeInterval?
  private var brake: TimeInterval?
  static let coastDuration = 0.32
  var coasting: Bool { brake != nil }

  func degrees(at time: TimeInterval) -> Double {
    var elapsed = start.map { max(0, time - $0) } ?? 0
    if let brake {
      // Integrate a linear deceleration from 12 degrees/s to zero.
      let t = min(Self.coastDuration, max(0, time - brake))
      elapsed = t * (1 - t / (2 * Self.coastDuration))
    }
    return (accumulated + elapsed * 12).truncatingRemainder(dividingBy: 360)
  }

  mutating func setSpinning(_ spinning: Bool, at time: TimeInterval, coast: Bool = false) {
    accumulated = degrees(at: time)
    brake = !spinning && coast && start != nil ? time : nil
    start = spinning ? time : nil
  }
}

struct ListeningArtwork: View {
  @Environment(Player.self) private var player
  @Environment(\.accessibilityReduceMotion) private var reduce
  @Environment(\.accessibilityReduceTransparency) private var solid
  @Environment(\.colorScheme) private var scheme
  let art: String
  let seed: String
  let palette: CoverPalette
  let layout: ListeningLayout

  var body: some View {
    let style = player.pulseStyle
    let hideSpectrum =
      !player.showPulse || reduce || player.current?.live == true || style == .minimal
    let metrics = VinylLayout(layout)
    let side = metrics.diameter
    let dark = scheme == .dark
    let spinning = player.motionActive(reduce: reduce)
    let canAnimate = player.motionAllowed(reduce: reduce)
    Group {
      if player.usesWater {
        WaterSpectrum(palette: palette, active: spinning, animated: canAnimate)
          .frame(width: layout.cover * 1.32, height: metrics.height)
          .offset(y: -layout.cover * 0.058)
          .transition(.opacity)
      } else {
        VStack(spacing: metrics.gap) {
          ZStack {
            Circle().fill(.black)
              .shadow(
                color: .black.opacity(dark ? 0.48 : 0.22), radius: side * 0.036, y: side * 0.029
              )
              .shadow(color: .black.opacity(0.18), radius: side * 0.007, y: side * 0.005)
            RecordSurface()
            RecordLabel(
              art: art, seed: seed, spinning: spinning,
              canCoast: canAnimate && !player.waiting && player.failure == nil
            )
            .frame(width: side / 2, height: side / 2)
            Spindle().frame(width: side * 0.027, height: side * 0.027)
          }
          .frame(width: side, height: side)
          .background {
            if !solid {
              Circle().fill(
                RadialGradient(
                  colors: [palette.ink.opacity(dark ? 0.42 : 0.24), palette.ink.opacity(0)],
                  center: .center, startRadius: side * 0.33, endRadius: side * 0.73)
              ).frame(width: side * 1.48, height: side * 1.48)
            }
          }
          .overlay {
            if player.showTonearm {
              VinylTonearm(side: side, reduce: reduce).transition(.opacity)
            }
          }
          .animation(reduce ? nil : .easeInOut(duration: 0.2), value: player.showTonearm)
          .offset(y: hideSpectrum ? metrics.soloOffset : 0)
          .animation(reduce ? nil : .easeInOut(duration: 0.38), value: hideSpectrum)
          if !hideSpectrum {
            RecordSpectrum(palette: palette, style: style)
              .frame(width: metrics.spectrum.width, height: metrics.spectrum.height)
              .id(style).transition(.opacity)
          }
        }
        .padding(.top, metrics.top)
      }
    }
    .frame(width: layout.controls, height: metrics.height, alignment: .top)
    .animation(reduce ? nil : .easeInOut(duration: 0.26), value: style)
    .animation(reduce ? nil : .easeInOut(duration: 0.26), value: player.showPulse)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

// Concentric cuts are rotationally symmetric. Keep them and the two fixed light
// sources out of the animation timeline and only turn the printed paper.
struct RecordSurface: View {
  @Environment(\.displayScale) private var scale
  var body: some View {
    Canvas { context, size in
      let r = size.width / 2
      guard r > 0 else { return }
      let center = CGPoint(x: r, y: r)
      func circle(_ radius: CGFloat) -> Path {
        let x = r * (1 - radius)
        return Path(ellipseIn: CGRect(x: x, y: x, width: 2 * (r - x), height: 2 * (r - x)))
      }
      func ring(_ radius: CGFloat, _ width: CGFloat, _ color: Color) {
        context.stroke(circle(radius), with: .color(color), lineWidth: width)
      }
      let light = GraphicsContext.Shading.conicGradient(
        Gradient(stops: [
          .init(color: .white.opacity(0.02), location: 0),
          .init(color: .white.opacity(0.09), location: 0.08),
          .init(color: .white.opacity(0.50), location: 0.128),
          .init(color: .white.opacity(0.24), location: 0.15),
          .init(color: .white.opacity(0.04), location: 0.21),
          .init(color: .clear, location: 0.34),
          .init(color: .white.opacity(0.17), location: 0.405),
          .init(color: .clear, location: 0.46),
          .init(color: .white.opacity(0.08), location: 0.56),
          .init(color: .white.opacity(0.47), location: 0.61),
          .init(color: .white.opacity(0.73), location: 0.625),
          .init(color: .white.opacity(0.18), location: 0.666),
          .init(color: .white.opacity(0.03), location: 0.73),
          .init(color: .clear, location: 0.82),
          .init(color: .white.opacity(0.14), location: 0.91),
          .init(color: .white.opacity(0.02), location: 1),
        ]), center: center)
      context.fill(circle(1), with: .color(Color(red: 0.064, green: 0.066, blue: 0.076)))
      context.opacity = 0.42
      context.fill(circle(0.981), with: light)
      context.opacity = 1
      // Keep cuts over two physical pixels apart to avoid moiré at 1×.
      let cuts = max(1, Int(r * min(0.26, 0.156 * scale)))
      for i in 0..<cuts {
        let f = (CGFloat(i) + 0.09 * sin(CGFloat(i) * 1.41)) / CGFloat(cuts)
        let radius = 0.576 + 0.394 * f
        let quiet = [0.64, 0.742, 0.81, 0.918].contains { abs($0 - radius) < 0.197 / CGFloat(cuts) }
        let variation = 0.5 + 0.5 * sin(CGFloat(i) * 4.1)
        ring(radius, quiet ? 1.6 : 0.65, .black.opacity(quiet ? 0.72 : 0.32))
        let ridge = radius + 0.162 / CGFloat(cuts)
        ring(ridge, 0.48, .white.opacity(0.052 + variation * 0.052))
        context.opacity = quiet ? 0.08 : 0.18 + variation * 0.27
        context.stroke(circle(ridge), with: light, lineWidth: 0.56)
        context.opacity = 1
      }
      for edge in [0.992, 0.979, 0.568, 0.517] {
        ring(edge, 1.5, .black.opacity(0.8))
        context.stroke(circle(edge - 0.004), with: light, lineWidth: 0.9)
      }
      ring(0.997, 0.7, .white.opacity(0.33))
      ring(0.54, r * 0.026, .black.opacity(0.3))
      ring(0.502, r * 0.015, .black)
    }
  }
}

private struct RecordLabel: View {
  let art: String
  let seed: String
  let spinning: Bool
  let canCoast: Bool
  @State private var rotation = VinylRotation()

  var body: some View {
    // Change only the print, keeping the spindle, circular mask and clock
    // in place even when the lyrics column also changes.
    let label = ZStack {
      Cover(art, 0, seed: seed, recordLabel: true)
        .id([art, seed]).transition(.opacity)
    }
    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !spinning && !rotation.coasting)) {
      _ in
      label.rotationEffect(.degrees(rotation.degrees(at: CACurrentMediaTime())))
    }
    .clipShape(Circle())
    .task(id: [spinning, canCoast]) {
      rotation.setSpinning(spinning, at: CACurrentMediaTime(), coast: canCoast)
      guard rotation.coasting else { return }
      try? await Task.sleep(for: .seconds(VinylRotation.coastDuration))
      guard !Task.isCancelled else { return }
      rotation.setSpinning(false, at: CACurrentMediaTime())
    }
    .overlay {
      Circle().strokeBorder(.white.opacity(0.24), lineWidth: 1)
      Circle().inset(by: 2).strokeBorder(.black.opacity(0.14), lineWidth: 0.5)
    }
  }
}

private struct Spindle: View {
  var body: some View {
    Circle().fill(.black.opacity(0.82))
      .overlay {
        Circle().fill(
          LinearGradient(
            colors: [.white, Color(white: 0.82), Color(white: 0.39), Color(white: 0.83)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        ).scaleEffect(0.78)
      }
      .shadow(color: .black.opacity(0.55), radius: 1, y: 1)
  }
}
