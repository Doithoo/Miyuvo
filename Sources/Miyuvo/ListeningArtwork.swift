import SwiftUI

// Keep the artwork and its wash independent of the animation clock.
struct ListeningArtwork: View {
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.accessibilityReduceMotion) var reduce
  @Environment(Player.self) var player
  let art: String
  let palette: CoverPalette
  let layout: ListeningLayout
  let width: CGFloat
  let lyrics: Bool

  var body: some View {
    let side = layout.cover
    let span = lyrics ? (layout.controls - side) / 2 + layout.gap * 0.81 : nil
    Group {
      if reduceTransparency {
        Cover(art, min(23, side * 0.046), seed: player.current?.coverSeed ?? "")
      } else {
        Cover(art, 0, seed: player.current?.coverSeed ?? "").mask { ArtworkFeather.cover }
      }
    }
    .id(art).transition(.opacity).animation(reduce ? nil : .easeInOut(duration: 0.55), value: art)
    .frame(width: side, height: side)
    .background {
      Group {
        if player.pulseStyle != .minimal {
          CoverMotion(palette: palette, side: side, style: player.pulseStyle, lyricSpan: span)
            .frame(width: lyrics ? side * 1.62 : width, height: side * 1.62)
            .id(player.pulseStyle).transition(.opacity)
        }
      }.animation(reduce ? nil : .easeInOut(duration: 0.22), value: player.pulseStyle)
    }
    .background {
      if !reduceTransparency, let wash = palette.wash {
        Image(decorative: wash, scale: 1)
          .resizable().interpolation(.high)
          .frame(width: side + 2 * min(side * 0.18, span ?? side), height: side * 1.24)
          .mask { ArtworkFeather.wash }
          .opacity(0.48)
          .allowsHitTesting(false)
      }
    }
  }
}

struct ArtworkFeather: View {
  // Keep fine print near the bottom of the artwork legible.
  static let cover = ArtworkFeather(horizontal: 0.082, vertical: 0.062)
  static let wash = ArtworkFeather(horizontal: 0.28, vertical: 0.28)
  private let horizontal: CGFloat
  private let vertical: CGFloat

  private func ramp(_ inset: CGFloat) -> Gradient {
    Gradient(stops: [
      .init(color: .clear, location: 0),
      .init(color: .white.opacity(0.18), location: inset * 0.24),
      .init(color: .white.opacity(0.84), location: inset * 0.7),
      .init(color: .white, location: inset),
      .init(color: .white, location: 1 - inset),
      .init(color: .white.opacity(0.84), location: 1 - inset * 0.7),
      .init(color: .white.opacity(0.18), location: 1 - inset * 0.24),
      .init(color: .clear, location: 1),
    ])
  }

  var body: some View {
    LinearGradient(gradient: ramp(horizontal), startPoint: .leading, endPoint: .trailing)
      .mask {
        LinearGradient(gradient: ramp(vertical), startPoint: .top, endPoint: .bottom)
      }
  }
}
