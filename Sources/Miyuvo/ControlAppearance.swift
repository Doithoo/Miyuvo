import SwiftUI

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
