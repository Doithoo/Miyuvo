import SwiftUI

// Design coordinates relative to a 348 pt disc. The cartridge tip sweeps the
// playable grooves (0.91 to 0.61 of the radius), clear of the paper at 0.50.
enum TonearmGeometry {
  static let diameter: CGFloat = 348
  static let pivot = CGPoint(x: 183, y: -153)
  static let parked = -10.0
  static let cartridge = CGPoint(x: -11, y: 133)
  static let tilt = Angle.degrees(31.3)

  static func angle(elapsed: Double, duration: Double) -> Double {
    guard duration.isFinite, duration > 0, elapsed.isFinite else { return 0 }
    return 21 * min(1, max(0, elapsed / duration))
  }
}

struct TonearmCue: Equatable {
  let track: String?
  let animated: Bool

  @MainActor init(_ player: Player, reduce: Bool) {
    let playing = player.playing && !player.waiting && player.failure == nil
    track = playing && player.current?.live == false ? player.current?.id : nil
    animated = player.motionAllowed(reduce: reduce)
  }
}

struct VinylTonearm: View {
  @Environment(Player.self) private var player
  let side: CGFloat
  let reduce: Bool
  @State private var angle = TonearmGeometry.parked
  @State private var lifted = true
  @State private var destination: String?

  private var groove: Double {
    TonearmGeometry.angle(elapsed: player.progress.elapsed, duration: player.progress.duration)
  }

  var body: some View {
    let cue = TonearmCue(player, reduce: reduce)
    let following = cue.animated && !lifted && destination == cue.track && cue.track != nil
    TonearmAssembly(side: side, degrees: angle, lifted: lifted)
      .task(id: cue) { await move(to: cue) }
      .onChange(of: following ? groove : nil) { _, target in
        // A fractional-pixel change should not start a new animation on every clock tick.
        guard let target, abs(target - angle) >= 0.1 else { return }
        if abs(target - angle) > 0.75 {
          withAnimation(.easeOut(duration: 0.24)) { angle = target }
        } else {
          angle = target
        }
      }
  }

  // Only discrete transport changes start a move. Progress updates cannot
  // interrupt the swing, and a new cue cancels any pending needle drop.
  @MainActor private func move(to cue: TonearmCue) async {
    guard !Task.isCancelled else { return }
    guard cue.animated else {
      destination = cue.track
      lifted = cue.track == nil
      angle = lifted ? TonearmGeometry.parked : groove
      return
    }
    if let destination, destination != cue.track {
      if !lifted {
        withAnimation(.easeOut(duration: 0.11)) { lifted = true }
        try? await Task.sleep(for: .milliseconds(110))
        guard !Task.isCancelled else { return }
      }
      withAnimation(.easeInOut(duration: 0.38)) { angle = TonearmGeometry.parked }
      self.destination = nil
      guard cue.track != nil else { return }
      try? await Task.sleep(for: .milliseconds(380))
      guard !Task.isCancelled else { return }
    }
    guard let track = cue.track else { return }
    if destination == track && !lifted {
      angle = groove
      return
    }
    destination = track
    withAnimation(.easeInOut(duration: 0.43)) { angle = groove }
    try? await Task.sleep(for: .milliseconds(430))
    guard !Task.isCancelled else { return }
    withAnimation(.easeInOut(duration: 0.15)) {
      angle = groove
      lifted = false
    }
  }
}

// Keep the bearing fixed. The tube, counterweight and cartridge form one
// rigid piece rotating around the centre of the bearing.
struct TonearmAssembly: View {
  let side: CGFloat
  let degrees: Double
  let lifted: Bool

  var body: some View {
    let scale = side / TonearmGeometry.diameter
    let pivot = TonearmGeometry.pivot
    ZStack {
      Canvas { context, size in
        context.translateBy(x: size.width / 2, y: size.height / 2)
        context.scaleBy(x: scale, y: scale)
        ArmDrawing.bearing(&context)
      }
      .frame(width: 44 * scale, height: 44 * scale)
      .shadow(color: .black.opacity(0.4), radius: 3 * scale, x: scale, y: 5 * scale)

      ArmTube(degrees: degrees)
        .frame(width: 128 * scale, height: 204 * scale)
        .shadow(
          color: .black.opacity(lifted ? 0.36 : 0.54), radius: (lifted ? 4 : 2) * scale,
          x: scale, y: (lifted ? 8 : 3) * scale
        )
        .offset(x: -24 * scale, y: 62 * scale)
    }
    .offset(x: pivot.x * scale, y: pivot.y * scale)
  }
}

// Rotate the vector paths before rasterizing so the fine edges of the metal
// remain sharp at 1x. Only this small canvas animates during the swing.
private struct ArmTube: View, Animatable {
  var degrees: Double
  var animatableData: Double {
    get { degrees }
    set { degrees = newValue }
  }

  var body: some View {
    Canvas { context, size in
      let scale = size.height / 204
      context.scaleBy(x: scale, y: scale)
      context.translateBy(x: 88, y: 40)
      context.rotate(by: .degrees(degrees))
      ArmDrawing.arm(&context)
    }
  }
}

private enum ArmDrawing {
  typealias Finish = GraphicsContext.Shading

  private static func color(_ rgb: Int) -> Color {
    Color(
      red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }

  private static func gradient(_ stops: [(CGFloat, Int)]) -> Gradient {
    Gradient(stops: stops.map { .init(color: color($0.1), location: $0.0) })
  }

  static let metal = gradient([
    (0, 0x494e59), (0.095, 0x969ca8), (0.26, 0xedeef3), (0.43, 0xd0d3da),
    (0.65, 0xa2a8b4), (0.87, 0x7d818a), (1, 0x4a505d),
  ])
  static let carbon = gradient([
    (0, 0x191c23), (0.21, 0x454953), (0.49, 0x303540), (0.8, 0x20242d), (1, 0x14181e),
  ])
  static let rim = gradient([
    (0, 0xf3f5fa), (0.22, 0xb7bfcb), (0.4, 0x828994), (0.51, 0x555b64),
    (0.65, 0x9da4b0), (0.9, 0x626976), (1, 0x454958),
  ])
  static let cap = gradient([
    (0, 0xedf0f6), (0.32, 0xd6dae0), (0.68, 0xa0a7b2), (1, 0x868d9b),
  ])
  static let black = gradient([(0, 0x505665), (0.54, 0x222631), (1, 0x11141a)])

  static func finish(_ surface: Gradient, _ rect: CGRect) -> Finish {
    let horizontal = surface == metal || surface == carbon
    return .linearGradient(
      surface, startPoint: rect.origin,
      endPoint: CGPoint(x: rect.maxX, y: horizontal ? rect.minY : rect.maxY))
  }

  static func disc(_ ctx: inout GraphicsContext, _ r: CGFloat, _ surface: Gradient) {
    let rect = CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)
    ctx.fill(Path(ellipseIn: rect), with: finish(surface, rect))
  }

  static func band(
    _ ctx: inout GraphicsContext, _ width: CGFloat, _ y: CGFloat, _ height: CGFloat,
    _ corner: CGFloat, _ surface: Gradient
  ) {
    let rect = CGRect(x: -width / 2, y: y, width: width, height: height)
    ctx.fill(Path(roundedRect: rect, cornerRadius: corner), with: finish(surface, rect))
  }

  static func bearing(_ ctx: inout GraphicsContext) {
    disc(&ctx, 21.2, rim)
    disc(&ctx, 20.6, black)
    disc(&ctx, 18.7, rim)
    disc(&ctx, 17.5, black)
    disc(&ctx, 15, carbon)
  }

  static func arm(_ ctx: inout GraphicsContext) {
    func elbow(_ dx: CGFloat) -> Path {
      Path { path in
        path.move(to: CGPoint(x: dx, y: 110))
        path.addQuadCurve(to: CGPoint(x: dx - 4, y: 122), control: CGPoint(x: dx, y: 116))
        path.addLine(to: CGPoint(x: dx - 15, y: 140))
      }
    }
    ctx.fill(Path(CGRect(x: -4, y: -31, width: 8, height: 142)), with: .color(color(0x12151c)))
    ctx.stroke(elbow(0), with: .color(color(0x12151c)), lineWidth: 8)
    band(&ctx, 6.5, -27, 138, 0, metal)
    ctx.stroke(elbow(0), with: .color(color(0xb0b5bf)), lineWidth: 6.45)
    ctx.stroke(elbow(-1.44), with: .color(color(0xe2e5eb)), lineWidth: 1.45)
    ctx.stroke(elbow(2.25), with: .color(color(0x737988)), lineWidth: 1.45)
    band(&ctx, 11.4, -22, 48, 1.9, carbon)
    band(&ctx, 10.4, 23, 2.5, 0.6, metal)
    band(&ctx, 18.2, -34, 13, 2.5, carbon)
    band(&ctx, 17.8, -33.4, 2.5, 1.2, metal)
    band(&ctx, 17.8, -23.6, 1.25, 0, metal)
    disc(&ctx, 12.7, black)
    disc(&ctx, 11.5, rim)
    disc(&ctx, 10, cap)
    disc(&ctx, 4.4, black)
    disc(&ctx, 3.6, rim)
    var slot = Path()
    slot.move(to: CGPoint(x: -1.6, y: 1.3))
    slot.addLine(to: CGPoint(x: 1.6, y: -1.3))
    ctx.stroke(
      slot, with: .color(color(0x525867)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
    ctx.translateBy(x: TonearmGeometry.cartridge.x, y: TonearmGeometry.cartridge.y)
    ctx.rotate(by: TonearmGeometry.tilt)
    head(&ctx)
  }

  static func head(_ ctx: inout GraphicsContext) {
    band(&ctx, 9.2, -7.8, 9, 1.5, carbon)
    band(&ctx, 9.8, -4.9, 1.9, 0, metal)
    var lever = Path()
    lever.move(to: CGPoint(x: 5, y: 6))
    lever.addLine(to: CGPoint(x: 15, y: 4.2))
    lever.addLine(to: CGPoint(x: 18, y: 4.6))
    ctx.stroke(
      lever, with: .color(color(0xa4a9b2)), style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
    band(&ctx, 10, 7, 20, 1.4, black)
    ctx.fill(
      Path(roundedRect: CGRect(x: -4.3, y: 23, width: 8.6, height: 3.6), cornerRadius: 1),
      with: .color(color(0xee844d)))
    let shell = Path(
      roundedRect: CGRect(x: -7.6, y: -1, width: 15.2, height: 24), cornerRadius: 2.7)
    ctx.fill(shell, with: finish(carbon, shell.boundingRect))
    ctx.stroke(shell, with: .color(color(0x9a9fac)), lineWidth: 0.68)
    band(&ctx, 10.8, 1, 19.5, 1.3, rim)
    band(&ctx, 8.8, 1.7, 18, 1.4, black)
    ctx.fill(
      Path(ellipseIn: CGRect(x: -1.35, y: 3.65, width: 2.7, height: 2.7)),
      with: .color(color(0xb7bfcb)))
    band(&ctx, 2.4, 11, 5, 1, rim)
  }
}
