import SwiftUI

struct StatusMenuActions: ViewModifier {
  let lifecycle: Lifecycle
  @Environment(\.openWindow) private var openWindow
  @Environment(\.openSettings) private var openSettings

  func body(content: Self.Content) -> some View {
    content.onAppear {
      lifecycle.statusMenu.openMain = { [openWindow, weak lifecycle = lifecycle] in
        lifecycle?.player?.setMainWindowClosed(false)
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
      }
      lifecycle.statusMenu.openSettings = { [openSettings] in
        NSApp.activate(ignoringOtherApps: true)
        openSettings()
      }
      #if DEBUG
        if ProcessInfo.processInfo.environment["MIYUVO_MEASURE_BACKGROUND"] == "1" {
          PreviewPerformance.reopen = lifecycle.statusMenu.openMain
        }
      #endif
      lifecycle.statusMenu.install(for: lifecycle)
    }
  }
}

// Keep the SwiftUI MenuBarExtra and its left click, including the live lyric label.
// The local monitor belongs to the app so it survives closing the main window.
@MainActor final class StatusMenu {
  var openMain: (() -> Void)?
  var openSettings: (() -> Void)?
  private var monitor: Any?

  static func isSecondary(_ type: NSEvent.EventType, flags: NSEvent.ModifierFlags) -> Bool {
    type == .rightMouseDown || (type == .leftMouseDown && flags.contains(.control))
  }

  // The status button can use vibrant dark on a light desktop. Resolve the
  // menu independently on each click, even when no player window is open.
  static func appearance(for preference: String?, system: NSAppearance) -> NSAppearance {
    switch preference.flatMap(Appearance.init(rawValue:)) ?? .system {
    case .system: return system
    case .light: return NSAppearance(named: .aqua) ?? system
    case .dark: return NSAppearance(named: .darkAqua) ?? system
    }
  }

  func install(for lifecycle: Lifecycle) {
    guard monitor == nil else { return }
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) {
      [weak lifecycle] event in
      guard Self.isSecondary(event.type, flags: event.modifierFlags),
        let view = event.window?.contentView,
        let button = view.hitTest(event.locationInWindow) as? NSStatusBarButton,
        let menu = lifecycle?.statusPlayerMenu()
      else { return event }
      button.highlight(true)
      defer { button.highlight(false) }
      // AppKit positions the content, leaving room for the native menu inset.
      let edge = button.isFlipped ? button.bounds.maxY + 10 : button.bounds.minY - 10
      let origin = NSPoint(x: button.bounds.minX, y: edge)
      menu.popUp(positioning: nil, at: origin, in: button)
      return nil
    }
  }

  func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    openMain = nil
    openSettings = nil
  }
}
