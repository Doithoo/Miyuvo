import SwiftUI

enum SearchRole {
  case toolbar, tracks, settings, collection, charts

  var prompt: String {
    switch self {
    case .toolbar: "搜索歌曲或艺人"
    case .tracks: "在歌曲中查找"
    case .settings: "搜索设置"
    case .collection: "在资料库中查找"
    case .charts: "筛选榜单"
    }
  }
}

// Track the actual editor. A previous field can finish editing after
// another one has taken focus, especially when switching between cached lists.
@MainActor @Observable final class SearchFocus {
  @ObservationIgnored weak var toolbar: NSTextField?
  @ObservationIgnored weak var settings: NSTextField?
  @ObservationIgnored weak var panel: NSView?
  @ObservationIgnored weak var searchBounds: NSView?
  private(set) var active: SearchTarget?

  var showingPanel: Bool {
    guard let field = active?.field else { return false }
    return field === toolbar
  }

  func begin(_ target: SearchTarget) { active = target }
  func end(_ target: SearchTarget) {
    if active === target { active = nil }
  }
  func dismiss() {
    guard let target = active else { return }
    if let field = target.field, field.currentEditor() != nil {
      field.window?.makeFirstResponder(nil)
    }
    end(target)
  }
}

@MainActor final class SearchTarget {
  weak var field: NSTextField?
  func focus() {
    guard let field, field.currentEditor() == nil else { return }
    field.window?.makeFirstResponder(field)
  }
}

struct SearchBox: View {
  @Environment(Library.self) private var lib
  @Environment(\.appearsActive) private var activeWindow
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var target = SearchTarget()
  @State private var hover = false
  let role: SearchRole
  @Binding var text: String
  let width: CGFloat
  private var toolbar: Bool { role == .toolbar }
  private var radius: CGFloat { role == .settings ? 9 : toolbar ? 17 : 15 }
  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: radius, style: role == .settings ? .continuous : .circular)
  }
  private var focus: SearchFocus { lib.searchFocus }

  var body: some View {
    let editing = focus.active === target
    let focused = editing && activeWindow
    let hot = hover && activeWindow && enabled
    let strong = contrast == .increased
    HStack(spacing: toolbar ? 8 : 6) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: toolbar ? 13 : 12, weight: .medium))
        .foregroundStyle(focused ? Color.accentColor : Color.secondary)
        .accessibilityHidden(true)
      SearchInput(library: lib, target: target, role: role, text: $text)
        .frame(maxWidth: .infinity).frame(height: 17)
      if !text.isEmpty {
        Button {
          text = ""
          target.focus()
        } label: {
          Image(systemName: "xmark.circle.fill").font(.system(size: 13))
            .foregroundStyle(.secondary).frame(width: 20, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain).controlHint(toolbar ? "清除搜索" : "清除筛选")
      }
    }
    .padding(.leading, toolbar ? 13 : 10)
    .padding(.trailing, text.isEmpty ? 10 : 6)
    .frame(width: width, height: toolbar ? 34 : role == .settings ? 32 : 30)
    .background {
      if toolbar {
        Color.clear.miyuvoGlass(in: shape).background(SearchBounds(focus: focus))
      } else {
        shape.fill(.primary.opacity(focused ? 0.035 : hot ? 0.085 : 0.055))
      }
    }
    .overlay {
      shape.strokeBorder(
        focused
          ? Color.accentColor.opacity(strong ? 1 : 0.72)
          : Color.primary.opacity(strong ? 0.34 : hot ? 0.18 : toolbar ? 0.07 : 0),
        lineWidth: focused ? (strong ? 2.5 : 1.75) : 1
      ).allowsHitTesting(false)
    }
    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: focused)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hot)
    .contentShape(Rectangle())
    .onHover { hover = $0 }
    .onTapGesture { target.focus() }
    .background {
      if editing {
        OutsideSearchClick(focus: focus, target: target, toolbar: toolbar)
          .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) {
            event in
            if let window = event.object as? NSWindow, window === target.field?.window,
              focus.active === target
            {
              focus.dismiss()
            }
          }
      }
    }
    .onDisappear {
      if focus.active === target { focus.dismiss() }
    }
  }
}

private final class SearchField: NSTextField {
  var onFocus: (() -> Void)?
  // Don't take automatic initial focus when a window is first presented.
  override var canBecomeKeyView: Bool { window?.isVisible == true && super.canBecomeKeyView }

  override func becomeFirstResponder() -> Bool {
    let focused = super.becomeFirstResponder()
    if focused {
      DispatchQueue.main.async { [weak self] in
        guard let self, currentEditor() != nil, window?.isKeyWindow == true else { return }
        onFocus?()
      }
    }
    return focused
  }
}

private struct SearchInput: NSViewRepresentable {
  let library: Library
  let target: SearchTarget
  let role: SearchRole
  @Binding var text: String
  private var focus: SearchFocus { library.searchFocus }

  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NSTextField {
    let field = SearchField()
    field.onFocus = { [weak coordinator = context.coordinator] in coordinator?.begin() }
    field.placeholderString = role.prompt
    field.setAccessibilityLabel(role.prompt)
    field.isBezeled = false
    field.cell?.sendsActionOnEndEditing = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.font = .systemFont(ofSize: 13)
    field.usesSingleLineMode = true
    field.lineBreakMode = .byTruncatingTail
    field.setContentHuggingPriority(.defaultLow, for: .horizontal)
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    field.delegate = context.coordinator
    field.target = context.coordinator
    field.action = #selector(Coordinator.submit(_:))
    target.field = field
    if role == .toolbar { focus.toolbar = field }
    if role == .settings { focus.settings = field }
    return field
  }

  func updateNSView(_ field: NSTextField, context: Context) {
    context.coordinator.input = self
    if field.isEnabled != context.environment.isEnabled {
      field.isEnabled = context.environment.isEnabled
    }
    if field.stringValue != text && (field.currentEditor() as? NSTextView)?.hasMarkedText() != true
    {
      field.stringValue = text
    }
  }

  @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
    var input: SearchInput
    init(_ input: SearchInput) { self.input = input }
    func begin() { input.focus.begin(input.target) }
    func controlTextDidBeginEditing(_ notification: Notification) { begin() }
    func controlTextDidEndEditing(_ notification: Notification) { input.focus.end(input.target) }
    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSTextField,
        (field.currentEditor() as? NSTextView)?.hasMarkedText() != true
      else { return }
      input.text = field.stringValue
    }
    @objc func submit(_ field: NSTextField) {
      guard (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
      input.text = field.stringValue
      field.window?.makeFirstResponder(nil)
      input.focus.end(input.target)
      if input.role == .toolbar { input.library.search() }
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool
    {
      guard !textView.hasMarkedText() else { return false }
      // Handle Return before the field editor reselects the submitted query.
      if selector == #selector(NSResponder.insertNewline(_:)), let field = control as? NSTextField {
        submit(field)
        return true
      }
      guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
      if input.role != .toolbar && !input.text.isEmpty {
        input.text = ""
      } else {
        control.window?.makeFirstResponder(nil)
        input.focus.end(input.target)
      }
      return true
    }
  }
}

struct SearchScopes: View {
  @Environment(\.activeAccent) private var accent
  let selection: Provider
  let select: (Provider) -> Void
  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 2) {
        ForEach(Provider.allCases) { provider in
          item(provider).frame(minWidth: provider == .library ? 57 : provider == .tx ? 51 : 44)
        }
      }
      VStack(spacing: 4) {
        HStack(spacing: 3) {
          ForEach(Provider.allCases.prefix(4)) { item($0) }
        }
        HStack(spacing: 3) {
          ForEach(Provider.allCases.dropFirst(4)) { item($0) }
        }
      }
    }
  }
  private func item(_ provider: Provider) -> some View {
    let active = selection == provider
    return Button {
      select(provider)
    } label: {
      Text(provider.rawValue).lineLimit(1)
        .font(.system(size: 12, weight: active ? .semibold : .regular))
        .foregroundStyle(active ? accent : Color(nsColor: .labelColor))
        .frame(maxWidth: .infinity).frame(height: 29)
        .background(active ? accent.opacity(0.13) : .clear, in: Capsule())
    }.buttonStyle(ControlButtonStyle(shape: Capsule(), tint: active ? accent : .primary))
      .accessibilityAddTraits(active ? .isSelected : [])
  }
}

private struct SearchBounds: NSViewRepresentable {
  let focus: SearchFocus
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    focus.searchBounds = view
    return view
  }
  func updateNSView(_ view: NSView, context: Context) { focus.searchBounds = view }
}

// Toolbar items are laid out by AppKit independently of the sidebar and the queue.
struct AnchoredSearchPanel: View {
  @Environment(Library.self) private var lib
  let windowWidth: CGFloat
  let sidebarWidth: CGFloat
  let queueOpen: Bool
  @State private var field: CGRect?
  static func leftEdge(field: CGRect, windowWidth: CGFloat) -> CGFloat {
    min(max(8, field.minX), max(8, windowWidth - field.width - 8))
  }
  var body: some View {
    let width = windowWidth < Layout.compactThreshold ? Layout.compactSearch : Layout.regularSearch
    let fallback = CGRect(
      x: (windowWidth + sidebarWidth - width) / 2, y: 0, width: width, height: 34)
    let bounds = field ?? fallback
    SearchPanel().frame(width: bounds.width)
      .offset(x: Self.leftEdge(field: bounds, windowWidth: windowWidth))
      .task(id: [windowWidth, sidebarWidth, queueOpen ? 1 : 0]) {
        // Recheck after the toolbar finishes resizing or swaps between its two widths.
        for delay in [0, 16, 80, 180] {
          if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
          guard !Task.isCancelled else { return }
          if let view = lib.searchFocus.searchBounds, view.window != nil, view.bounds.width > 0 {
            field = view.convert(view.bounds, to: nil)
          }
        }
      }
  }
}

struct SearchPanel: View {
  @Environment(Library.self) private var lib
  @State private var edited = false
  var body: some View {
    let term = lib.searchTerm
    VStack(alignment: .leading, spacing: 10) {
      Text("搜索范围").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
        .padding(.leading, 3)
      if AppNetwork.shared.offline {
        Text("离线播放 · 仅搜索我的音乐").foregroundStyle(.secondary)
      } else {
        SearchScopes(selection: lib.provider) { scope in
          lib.provider = scope
        }
        .onAppear { lib.guide.offer(.search) }
        .onDisappear { lib.guide.dismiss(.search) }
        GuideBubble(search: true)
        if lib.provider == .all {
          Text("综合搜索会将关键词发送至五个在线平台。")
            .font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 3)
        }
      }
      if !term.isEmpty {
        Divider().opacity(0.36)
        SearchSuggestion(title: actionTitle(term), submit: { submit(term) })
      }
      Divider().opacity(0.36)
      historySection
    }
    .onChange(of: lib.query) { _, _ in edited = true }
    .padding(12)
    .background(
      Color(nsColor: .textBackgroundColor).opacity(0.97), in: RoundedRectangle(cornerRadius: 16)
    )
    .miyuvoGlass(16)
    .contentShape(RoundedRectangle(cornerRadius: 16))
    .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
    .background(PanelBounds(focus: lib.searchFocus))
  }

  // Refocusing the previous results should show the whole list until typing starts.
  private var historyFilter: String {
    if !edited, case .search(let last, _) = lib.page, last == lib.searchTerm { return "" }
    return lib.searchTerm
  }

  @ViewBuilder private var historySection: some View {
    @Bindable var library = lib
    HStack(spacing: 8) {
      Text("搜索历史").fontWeight(.medium)
      Toggle("在本机保留搜索历史", isOn: $library.rememberSearch)
        .labelsHidden().toggleStyle(.switch).controlSize(.small)
        .hoverHint("仅在本机保留最近 \(Library.searchHistoryLimit) 条搜索，关闭后清空。")
      Spacer(minLength: 0)
      if !lib.rememberSearch {
        Text("仅存本机，最多 \(Library.searchHistoryLimit) 条")
      } else if lib.history.isEmpty {
        Text("暂无记录")
      } else {
        Button("清空全部") { lib.clearSearchHistory() }
          .buttonStyle(.plain).controlHint("清空全部搜索历史")
      }
    }.font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 3)
    if lib.rememberSearch && !lib.history.isEmpty {
      let matches = lib.recentSearches(matching: historyFilter)
      if matches.isEmpty {
        Text("没有匹配的历史记录").font(Design.detail).foregroundStyle(.secondary)
          .padding(.horizontal, 3).padding(.bottom, 4)
      } else {
        ScrollView {
          VStack(spacing: 0) {
            ForEach(matches, id: \.self) { term in
              SearchSuggestion(
                title: term, submit: { submit(term) }, remove: { lib.removeSearch(term) })
            }
          }
        }.frame(height: CGFloat(min(matches.count, 6)) * 32)
          .id(historyFilter)
      }
    }
  }

  private func submit(_ term: String) {
    lib.searchFocus.dismiss()
    lib.query = term
    lib.search()
  }

  private func actionTitle(_ term: String) -> String {
    if AppNetwork.shared.offline { return "在我的音乐中搜索「" + term + "」" }
    if lib.provider == .all { return "综合搜索「\(term)」" }
    let name = lib.provider == .audius ? " Audius " : lib.provider.rawValue
    return "在\(name)搜索「\(term)」"
  }

}

private struct SearchSuggestion: View {
  let title: String
  let submit: () -> Void
  var remove: (() -> Void)?
  @State private var hover = false

  var body: some View {
    HStack(spacing: 0) {
      Button(action: submit) {
        HStack(spacing: 10) {
          Image(systemName: remove == nil ? "magnifyingglass" : "clock")
            .frame(width: 14).foregroundStyle(.secondary)
          Text(title).lineLimit(1)
          Spacer(minLength: 0)
          if remove == nil { Image(systemName: "return").foregroundStyle(.secondary) }
        }
        .padding(.leading, 7).padding(.trailing, 8).frame(height: 32).contentShape(Rectangle())
      }.buttonStyle(.plain)
      if let remove {
        Button(action: remove) {
          Image(systemName: "xmark").font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary).opacity(hover ? 1 : 0)
            .frame(width: 26, height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.trailing, 10)
          .accessibilityLabel("移除搜索记录「\(title)」").hoverHint("移除这条搜索记录")
      }
    }.font(Design.detail)
      .background(.primary.opacity(hover ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 8))
      .contentShape(Rectangle()).onHover { hover = $0 }
  }
}

private struct PanelBounds: NSViewRepresentable {
  let focus: SearchFocus
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    focus.panel = view
    return view
  }
  func updateNSView(_ view: NSView, context: Context) {}
}

// Monitor only the current search box. Never consume the click meant for another control.
private struct OutsideSearchClick: NSViewRepresentable {
  let focus: SearchFocus
  let target: SearchTarget
  let toolbar: Bool
  final class Coordinator { var monitor: Any? }
  func makeCoordinator() -> Coordinator { Coordinator() }
  func makeNSView(context: Context) -> NSView {
    let bounds = NSView()
    context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    ) { [weak bounds] event in
      guard let bounds, let window = bounds.window, event.window === window, focus.active === target
      else { return event }
      let point = event.locationInWindow
      if bounds.convert(bounds.bounds, to: nil).contains(point) { return event }
      if toolbar, let panel = focus.panel, panel.window === window,
        panel.convert(panel.bounds, to: nil).contains(point)
      {
        return event
      }
      focus.dismiss()
      return event
    }
    return bounds
  }
  func updateNSView(_ view: NSView, context: Context) {}
  static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
    if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
  }
}
