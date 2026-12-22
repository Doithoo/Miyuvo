import SwiftUI

enum MainCloseAction: String {
  case ask, background, quit

  static func choice(for response: NSApplication.ModalResponse) -> Self? {
    switch response {
    case .alertFirstButtonReturn: return .background
    case .alertSecondButtonReturn: return .quit
    default: return nil
    }
  }
}

// Only the main window's traffic light uses this policy. Leave SwiftUI's
// window delegate and normal application termination intact.
struct MainWindowClose: NSViewRepresentable {
  @AppStorage("mainCloseAction") private var preference = MainCloseAction.ask
  let player: Player

  func makeNSView(context: Context) -> Hook { Hook() }
  func updateNSView(_ view: Hook, context: Context) {
    view.didReopen = { player.setMainWindowClosed(false) }
    view.willClose = { player.setMainWindowClosed(true) }
    view.request = { window in
      guard window.attachedSheet == nil else { return }
      if preference != .ask {
        perform(preference, window: window)
        return
      }
      let alert = NSAlert()
      alert.messageText = "关闭主窗口后继续播放吗？"
      alert.informativeText = "在后台运行时，音乐会继续播放。从菜单栏播放器可以返回主窗口。你也可以在「设置 → 通用」中更改选择。"
      alert.addButton(withTitle: "在后台运行")
      alert.addButton(withTitle: "退出 Miyuvo")
      alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
      alert.showsSuppressionButton = true
      alert.suppressionButton?.title = "记住我的选择"
      alert.beginSheetModal(for: window) { response in
        guard let action = MainCloseAction.choice(for: response) else { return }
        if alert.suppressionButton?.state == .on { preference = action }
        perform(action, window: window)
      }
    }
    view.install()
  }

  private func perform(_ action: MainCloseAction, window: NSWindow) {
    switch action {
    case .ask: break
    case .background:
      window.close()
    case .quit:
      NSApp.terminate(nil)
    }
  }

  final class Hook: NSView {
    var request: ((NSWindow) -> Void)?
    var didReopen: (() -> Void)?
    var willClose: (() -> Void)?
    private weak var button: NSButton?
    private weak var originalTarget: AnyObject?
    private var originalAction: Selector?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      // SwiftUI can reuse the closed window without calling onAppear again.
      NotificationCenter.default.removeObserver(self)
      if let window {
        // Covers both the red button and the system Close Window command.
        NotificationCenter.default.addObserver(
          self, selector: #selector(closing), name: NSWindow.willCloseNotification,
          object: window)
        NotificationCenter.default.addObserver(
          self, selector: #selector(becameMain), name: NSWindow.didBecomeMainNotification,
          object: window)
      }
      if ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] == nil, let window,
        window.frameAutosaveName.isEmpty
      {
        window.setFrameAutosaveName("MiyuvoMain")
      }
      install()
    }

    func install() {
      let close = window?.standardWindowButton(.closeButton)
      guard close !== button || close?.target !== self else { return }
      if let button, button.target === self {
        button.target = originalTarget
        button.action = originalAction
      }
      button = close
      originalTarget = close?.target
      originalAction = close?.action
      close?.target = self
      close?.action = #selector(handleClose)
    }

    @objc private func closing() { willClose?() }
    @objc private func becameMain() { didReopen?() }

    @objc private func handleClose() {
      if let window { request?(window) }
    }
  }
}
