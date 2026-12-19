import SwiftUI

extension EnvironmentValues {
  // Custom selection and transport controls should recede with their window.
  var activeAccent: Color { appearsActive ? .accentColor : .primary }
}

extension View {
  func neutralSegments() -> some View {
    pickerStyle(.segmented).modifier(SegmentTint())
  }
}

private struct SegmentTint: ViewModifier {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast

  @ViewBuilder func body(content: Self.Content) -> some View {
    if contrast == .increased {
      content
    } else {
      content.tint(scheme == .dark ? Color(white: 0.36) : .white)
    }
  }
}

struct SidebarRowLabel: View {
  @Environment(\.activeAccent) private var accent
  let icon: String
  let title: String
  let selected: Bool
  var compact = false

  var body: some View {
    HStack(spacing: compact ? 10 : 8) {
      Image(systemName: icon)
        .font(.system(size: compact ? 13 : 15, weight: compact ? .regular : .light))
        .symbolVariant(.none).frame(width: 19)
        .foregroundStyle(selected ? accent : Color.primary.opacity(0.72))
      Text(title).font(.system(size: 13, weight: selected ? .semibold : .regular)).lineLimit(1)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, compact ? 10 : 14).frame(height: 32)
    .background(
      selected ? accent.opacity(0.11) : .clear,
      in: RoundedRectangle(cornerRadius: 8, style: .continuous)
    )
    .contentShape(Rectangle())
  }
}
