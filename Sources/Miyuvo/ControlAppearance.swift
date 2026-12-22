import SwiftUI

// AppKit's tracking area includes the square corners even for a circular button.
// Cache the actual path at layout time. Pointer motion within it needs no view updates.
struct ControlTracking<Outline: Shape>: ViewModifier {
  let shape: Outline
  @Binding var hovering: Bool
  @State private var region = Path()

  static func contains(_ phase: HoverPhase, in path: Path) -> Bool {
    guard case .active(let point) = phase else { return false }
    return path.contains(point)
  }

  func body(content: Self.Content) -> some View {
    content.contentShape([.interaction, .focusEffect], shape)
      .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
        region = shape.path(in: CGRect(origin: .zero, size: size))
      }
      .onContinuousHover { phase in
        let inside = Self.contains(phase, in: region)
        if hovering != inside { hovering = inside }
      }
      .onDisappear { if hovering { hovering = false } }
  }
}

// Menus handle presses natively. Other controls also use the outline for press feedback.
struct ControlHover<Outline: Shape>: ViewModifier {
  let shape: Outline
  var pressed = false
  var tint = Color.primary
  var hint: String?
  @Environment(\.isEnabled) private var enabled
  @Environment(\.colorSchemeContrast) private var contrast
  @State private var hovering = false

  func body(content: Self.Content) -> some View {
    let opacity = Self.opacity(
      enabled: enabled, hovering: hovering, pressed: pressed, increased: contrast == .increased)
    let target = content.background(tint.opacity(opacity), in: shape)
      .modifier(ControlTracking(shape: shape, hovering: $hovering))
    if let hint {
      target.modifier(HoverHint(text: hint, tracked: hovering && enabled))
    } else {
      target
    }
  }

  static func opacity(enabled: Bool, hovering: Bool, pressed: Bool, increased: Bool) -> Double {
    guard enabled else { return 0 }
    if pressed { return increased ? 0.22 : 0.14 }
    return hovering ? (increased ? 0.13 : 0.08) : 0
  }
}

struct ControlButtonStyle<Outline: Shape>: ButtonStyle {
  let shape: Outline
  var tint = Color.primary
  var hint: String?
  @Environment(\.isEnabled) private var enabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .modifier(ControlHover(shape: shape, pressed: configuration.isPressed, tint: tint, hint: hint))
      .opacity(enabled ? 1 : 0.45)
  }
}

extension View {
  func controlButton(
    _ label: String, in shape: some Shape, shortcut: String? = nil, tint: Color = .primary
  ) -> some View {
    buttonStyle(ControlButtonStyle(
      shape: shape, tint: tint, hint: shortcut.map { label + "  " + $0 } ?? label
    )).accessibilityLabel(Text(verbatim: label))
  }

  func controlMenu(_ label: String, in shape: some Shape, tint: Color = .primary) -> some View {
    modifier(ControlHover(shape: shape, tint: tint, hint: label))
      .accessibilityLabel(Text(verbatim: label))
  }
}

extension EnvironmentValues {
  // Custom selection and transport controls should recede with their window.
  var activeAccent: Color { appearsActive ? .accentColor : .primary }

  // Main navigation keeps its color when another window (such as Settings) is key.
  var navigationBlue: Color { Color(nsColor: .systemBlue).opacity(appearsActive ? 1 : 0.8) }
}

struct SidebarRowLabel: View {
  enum Location { case main, settings }

  @Environment(\.activeAccent) private var accent
  @Environment(\.navigationBlue) private var navigationBlue
  let location: Location
  let icon: String
  let title: String
  let selected: Bool
  @Environment(\.colorSchemeContrast) private var contrast
  private var compact: Bool { location == .settings }

  private var iconColor: Color {
    if location == .main { return navigationBlue }
    return selected ? accent : Color.primary.opacity(0.72)
  }

  var body: some View {
    HStack(spacing: compact ? 10 : 8) {
      Image(systemName: icon)
        .font(.system(size: compact ? 13 : 15, weight: compact ? .regular : .light))
        .symbolVariant(.none).frame(width: 19)
        .foregroundStyle(iconColor)
      Text(title).font(.system(size: 13, weight: selected ? .semibold : .regular)).lineLimit(1)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, compact ? 10 : 14).frame(height: 32)
    .background(
      selected ? accent.opacity(contrast == .increased ? 0.23 : 0.11) : .clear,
      in: RoundedRectangle(cornerRadius: 8, style: .continuous)
    )
    .contentShape(Rectangle())
  }
}

struct TrackLikeButton: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast
  let library: Library
  let song: Song
  let size: CGFloat

  private var rose: Color {
    if contrast == .increased {
      return scheme == .dark
        ? Color(red: 1, green: 0.61, blue: 0.7) : Color(red: 0.73, green: 0.1, blue: 0.27)
    }
    return scheme == .dark
      ? Color(red: 1, green: 0.42, blue: 0.54) : Color(red: 0.88, green: 0.23, blue: 0.36)
  }

  var body: some View {
    let liked = library.liked(song)
    Glyph(liked ? "heart.fill" : "heart", liked ? "取消喜欢" : "喜欢", size) {
      library.like(song)
    }
    .foregroundStyle(liked ? rose : Color(nsColor: .secondaryLabelColor))
  }
}
