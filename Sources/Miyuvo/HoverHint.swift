import SwiftUI

// A single owner prevents an old exit event or delayed task from hiding a newer hint.
struct HintTiming {
  private(set) var owner: UUID?
  private(set) var visible = false
  private var lastShown: TimeInterval?
  mutating func enter(_ id: UUID, at now: TimeInterval) -> Int {
    let warm = visible || lastShown.map { now - $0 < 0.35 } == true
    owner = id
    visible = false
    return warm ? 40 : 260
  }
  mutating func reveal(_ id: UUID) -> Bool {
    guard owner == id else { return false }
    visible = true
    return true
  }
  mutating func leave(_ id: UUID, at now: TimeInterval) -> Bool {
    guard owner == id else { return false }
    if visible { lastShown = now }
    visible = false
    owner = nil
    return true
  }
}

@MainActor final class HintPresenter: NSObject {
  static let shared = HintPresenter()
  private var timing = HintTiming()
  private var pending: Task<Void, Never>?
  private var monitor: Any?
  private var panel: NSPanel?
  private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
  private override init() {
    super.init()
    for event in [
      NSApplication.didResignActiveNotification, NSWindow.didResignKeyNotification,
      NSMenu.didBeginTrackingNotification,
    ] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(dismissForNotification(_:)), name: event, object: nil)
    }
  }
  @objc private func dismissForNotification(_ notification: Notification) { cancel() }
  private func cancel() {
    if let id = timing.owner { leave(id) }
  }
  func leave(_ id: UUID) {
    guard timing.leave(id, at: now) else { return }
    pending?.cancel()
    pending = nil
    panel?.orderOut(nil)
    if let monitor {
      NSEvent.removeMonitor(monitor)
      self.monitor = nil
    }
  }
  func update(_ id: UUID, _ text: String, dark: Bool) {
    guard timing.owner == id else { return }
    if timing.visible { display(text, dark: dark) } else { enter(id, text, dark: dark) }
  }
  func enter(_ id: UUID, _ text: String, dark: Bool, brief: Bool = false) {
    if brief && timing.owner == id {
      pending?.cancel()
    } else {
      cancel()
      guard !text.isEmpty, NSEvent.pressedMouseButtons == 0 else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: [
        .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown,
      ]) { [weak self] event in
        self?.cancel()
        return event
      }
    }
    let delay = timing.enter(id, at: now)
    pending = Task {
      do { try await Task.sleep(for: .milliseconds(brief ? 0 : delay)) } catch { return }
      guard timing.reveal(id) else { return }
      display(text, dark: dark)
      do { try await Task.sleep(for: .seconds(brief ? 1 : 6)) } catch { return }
      leave(id)
    }
  }
  private func display(_ text: String, dark: Bool) {
    let point = NSEvent.mouseLocation
    guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else {
      cancel()
      return
    }
    let bounds = screen.visibleFrame.insetBy(dx: 6, dy: 6)
    let window =
      panel
      ?? NSPanel(
        contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered,
        defer: false)
    if panel == nil {
      panel = window
      window.level = .popUpMenu
      window.isOpaque = false
      window.backgroundColor = .clear
      window.hasShadow = false
      window.ignoresMouseEvents = true
      window.isReleasedWhenClosed = false
      window.animationBehavior = .none
      window.collectionBehavior = [
        .transient, .moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle,
      ]
    }
    let label = NSTextField(wrappingLabelWithString: String(text.prefix(240)))
    label.font = .systemFont(ofSize: 12)
    label.textColor = NSColor(white: dark ? 0.87 : 0.20, alpha: 1)
    label.lineBreakMode = .byCharWrapping
    label.maximumNumberOfLines = 4
    let width = min(
      330,
      ceil(
        (label.stringValue as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12)])
          .width) + 6)
    let height = min(
      64,
      ceil(
        label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 500)).height ?? 16)
    )
    let size = NSSize(width: width + 12, height: height + 8)
    let box = NSView(frame: NSRect(origin: .zero, size: size))
    let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    box.appearance = appearance
    box.wantsLayer = true
    box.layer?.cornerRadius = 6
    box.layer?.backgroundColor = NSColor(white: dark ? 0.18 : 0.925, alpha: 0.96).cgColor
    box.layer?.borderColor = NSColor(white: dark ? 1 : 0, alpha: 0.18).cgColor
    box.layer?.borderWidth = 1 / screen.backingScaleFactor
    label.frame = NSRect(x: 6, y: 4, width: width, height: height)
    box.addSubview(label)
    window.contentView = box
    let x = min(max(point.x - 8, bounds.minX), bounds.maxX - size.width)
    let below = point.y - 19 - size.height
    let y = below < bounds.minY ? point.y + 17 : below
    window.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
    window.orderFrontRegardless()
  }
}
struct HoverHint: ViewModifier {
  @Environment(\.colorScheme) private var scheme
  @State private var id = UUID()
  let text: String
  var tracked: Bool?
  private func update(_ inside: Bool) {
    if inside {
      HintPresenter.shared.enter(id, text, dark: scheme == .dark)
    } else {
      HintPresenter.shared.leave(id)
    }
  }

  func body(content: Self.Content) -> some View {
    let target = content.accessibilityHint(Text(verbatim: text))
      .onChange(of: text) { _, value in
        HintPresenter.shared.update(id, value, dark: scheme == .dark)
      }
      .onDisappear { HintPresenter.shared.leave(id) }
    if let tracked {
      target.onChange(of: tracked) { _, inside in update(inside) }
    } else {
      target.onHover(perform: update)
    }
  }
}
extension View {
  func hoverHint(_ text: String) -> some View { modifier(HoverHint(text: text)) }
}

enum MoreMenuLayout { static let side: CGFloat = 26 }
struct MoreActions<Actions: View>: View {
  let title: String
  private let actions: () -> Actions
  init(_ title: String, @ViewBuilder actions: @escaping () -> Actions) {
    self.title = title
    self.actions = actions
  }
  var body: some View {
    Menu {
      DeferredActions(build: actions)
    } label: {
      Image(systemName: "ellipsis").font(.system(size: 13, weight: .medium))
        .frame(width: MoreMenuLayout.side, height: MoreMenuLayout.side).contentShape(Circle())
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .frame(width: MoreMenuLayout.side, height: MoreMenuLayout.side).tint(.secondary)
      .controlMenu(title, in: Circle())
  }
}

// Let the menu request its content. Merely drawing an ellipsis never needs
// to enumerate playlists, evaluate download actions or construct submenus.
private struct DeferredActions<Actions: View>: View {
  let build: () -> Actions
  var body: some View { build() }
}
