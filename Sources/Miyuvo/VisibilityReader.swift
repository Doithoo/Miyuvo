import SwiftUI

struct VisibilityReader: NSViewRepresentable {
  let player: Player
  let reduce: Bool
  final class Probe: NSView {
    weak var player: Player?
    var reduce = false
    var closed = false
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      NotificationCenter.default.removeObserver(self)
      if let window {
        NotificationCenter.default.addObserver(
          self, selector: #selector(refresh), name: NSWindow.didChangeOcclusionStateNotification,
          object: window)
      }
      if window == nil {
        player?.mainWindowVisible = false
        player?.visualsVisible = false
      }
      refresh()
    }
    @objc func refresh() {
      DispatchQueue.main.async { [weak self] in
        guard let self, let window = self.window else { return }
        let visible =
          window.occlusionState.contains(.visible) && self.player?.mainWindowClosed == false
        self.player?.mainWindowVisible = visible
        self.player?.visualsVisible = !self.reduce && visible
      }
    }
  }
  func makeNSView(context: Context) -> Probe { Probe() }
  func updateNSView(_ view: Probe, context: Context) {
    if view.player !== player || view.reduce != reduce || view.closed != player.mainWindowClosed {
      view.player = player
      view.reduce = reduce
      view.closed = player.mainWindowClosed
      view.refresh()
    }
  }
}
