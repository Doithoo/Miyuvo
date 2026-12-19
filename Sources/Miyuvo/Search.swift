import SwiftUI

struct ToolbarSearch: View {
  @Environment(\.activeAccent) private var accent
  @Environment(Library.self) var lib
  let width: CGFloat
  @Binding var editing: Bool
  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium)).foregroundStyle(
        .secondary)
      SearchInput(library: lib, editing: $editing).frame(maxWidth: .infinity).frame(height: 17)
      if !lib.query.isEmpty {
        Button {
          lib.query = ""
          lib.focusSearch()
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }
        .buttonStyle(.plain).controlHint("清除搜索")
      }
    }.padding(.horizontal, 13).frame(width: width, height: 34)
      .contentShape(Capsule())
      .onTapGesture { if !editing { lib.focusSearch() } }
      .onChange(of: lib.page) { _, _ in
        if let field = lib.searchField, field.currentEditor() != nil {
          field.window?.makeFirstResponder(nil)
        }
        editing = false
      }
      .onDisappear { editing = false }
      .miyuvoGlass(18)
      .overlay {
        Capsule().strokeBorder(
          editing ? accent.opacity(0.6) : Color.primary.opacity(0.065),
          lineWidth: editing ? 2.5 : 1)
      }
  }
}

// Keep the field editor in the title bar reachable from the app menu.
private final class SearchField: NSTextField {
  var onFocus: (() -> Void)?
  // AppKit sends textDidBeginEditing only after the user modifies the text.
  override func becomeFirstResponder() -> Bool {
    let focused = super.becomeFirstResponder()
    if focused {
      DispatchQueue.main.async { [weak self] in
        guard let self, currentEditor() != nil else { return }
        onFocus?()
      }
    }
    return focused
  }
}

private struct SearchInput: NSViewRepresentable {
  let library: Library
  @Binding var editing: Bool

  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NSTextField {
    let field = SearchField()
    field.onFocus = { [weak coordinator = context.coordinator] in
      coordinator?.input.editing = true
    }
    field.placeholderString = "搜索歌曲或艺人"
    field.setAccessibilityLabel("搜索歌曲或艺人")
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
    library.searchField = field
    return field
  }
  func updateNSView(_ field: NSTextField, context: Context) {
    context.coordinator.input = self
    if field.stringValue != library.query
      && (field.currentEditor() as? NSTextView)?.hasMarkedText() != true
    {
      field.stringValue = library.query
    }
  }

  @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
    var input: SearchInput
    init(_ input: SearchInput) { self.input = input }
    func controlTextDidBeginEditing(_ notification: Notification) { input.editing = true }
    func controlTextDidEndEditing(_ notification: Notification) { input.editing = false }
    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSTextField else { return }
      input.library.query = field.stringValue
    }
    @objc func submit(_ field: NSTextField) {
      guard (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
      input.library.query = field.stringValue
      input.editing = false
      field.window?.makeFirstResponder(nil)
      input.library.search()
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool
    {
      guard !textView.hasMarkedText(), selector == #selector(NSResponder.cancelOperation(_:)) else {
        return false
      }
      control.window?.makeFirstResponder(nil)
      input.editing = false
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
        .contentShape(Capsule())
    }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
  }
}

struct SearchPanel: View {
  @Environment(Library.self) private var lib
  @Binding var editing: Bool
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
      Color(nsColor: .textBackgroundColor).opacity(0.52), in: RoundedRectangle(cornerRadius: 16)
    )
    .miyuvoGlass(16)
    .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
    .background(OutsideSearchClick(field: lib.searchField, dismiss: dismiss))
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) {
      event in
      if let window = event.object as? NSWindow, window === lib.searchField?.window { dismiss() }
    }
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
        Text("开启后仅存本机，最多 \(Library.searchHistoryLimit) 条")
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
    dismiss()
    lib.query = term
    lib.search()
  }

  private func actionTitle(_ term: String) -> String {
    if AppNetwork.shared.offline { return "在我的音乐中搜索「" + term + "」" }
    if lib.provider == .all { return "综合搜索「\(term)」" }
    let name = lib.provider == .audius ? " Audius " : lib.provider.rawValue
    return "在\(name)搜索「\(term)」"
  }

  private func dismiss() {
    editing = false
    if let field = lib.searchField, field.currentEditor() != nil {
      field.window?.makeFirstResponder(nil)
    }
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

// Let clicks through to the original controls, including the sidebar and player.
private struct OutsideSearchClick: NSViewRepresentable {
  weak var field: NSTextField?
  let dismiss: () -> Void

  final class Coordinator {
    var monitor: Any?
  }
  func makeCoordinator() -> Coordinator { Coordinator() }
  func makeNSView(context: Context) -> NSView {
    let panel = NSView()
    context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    ) { [weak panel, weak field] event in
      guard let panel, let window = panel.window, event.window === window else { return event }
      let point = event.locationInWindow
      if panel.convert(panel.bounds, to: nil).contains(point) { return event }
      if let field, field.convert(field.bounds, to: nil).insetBy(dx: -38, dy: -9).contains(point) {
        return event
      }
      dismiss()
      return event
    }
    return panel
  }
  func updateNSView(_ view: NSView, context: Context) {}
  static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
    if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
  }
}
