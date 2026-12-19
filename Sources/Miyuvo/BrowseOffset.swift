import SwiftUI

struct BrowseOffset: NSViewRepresentable {
  let key: String
  let ready: Bool
  final class Marker: NSView {
    var key = ""
    var ready = false
    var restored = false
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      NotificationCenter.default.removeObserver(self)
      if let scroll = enclosingScrollView {
        NotificationCenter.default.addObserver(
          self, selector: #selector(save), name: NSScrollView.didEndLiveScrollNotification,
          object: scroll)
        restore()
      }
    }
    @objc func save() {
      guard restored, ready, !key.isEmpty, let clip = enclosingScrollView?.contentView else {
        return
      }
      UserDefaults.standard.set(Double(clip.bounds.minY), forKey: key)
    }
    func restore() {
      DispatchQueue.main.async { [weak self] in
        guard let self, self.ready, !self.restored, !self.key.isEmpty,
          let scroll = self.enclosingScrollView, let doc = scroll.documentView
        else { return }
        let clip = scroll.contentView
        let maxY = max(0, doc.bounds.height - clip.bounds.height)
        guard UserDefaults.standard.object(forKey: self.key) != nil else {
          self.restored = true
          return
        }
        let y = UserDefaults.standard.double(forKey: self.key)
        if y > 0 && maxY == 0 { return }
        clip.scroll(to: NSPoint(x: 0, y: min(y, maxY)))
        scroll.reflectScrolledClipView(clip)
        self.restored = true
      }
    }
    override func layout() {
      super.layout()
      if !restored { restore() }
    }
  }
  func makeNSView(context: Context) -> Marker { Marker() }
  func updateNSView(_ view: Marker, context: Context) {
    if view.key != key || view.ready != ready {
      view.key = key
      view.ready = ready
      view.restored = false
      view.restore()
    }
  }
}
