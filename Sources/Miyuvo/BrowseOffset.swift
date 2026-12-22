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
        if let window {
          NotificationCenter.default.addObserver(
            self, selector: #selector(save), name: NSWindow.willCloseNotification, object: window)
        }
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

// Capture the clip offset once, before SwiftUI clears scrollPosition on close.
// Reading it on every wheel event would make the whole list participate in scrolling.
struct WindowOffset: NSViewRepresentable {
  @Environment(Library.self) private var library
  let page: Page
  let ready: Bool
  let enabled: Bool
  var capture: () -> Void = {}

  final class Marker: NSView {
    weak var library: Library?
    var page: Page?
    var ready = false
    var enabled = true
    private var closing = false
    var capture: (() -> Void)?
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      NotificationCenter.default.removeObserver(self)
      if let window {
        NotificationCenter.default.addObserver(
          self, selector: #selector(save), name: NSWindow.willCloseNotification, object: window)
        restore()
      }
    }
    @objc private func save() {
      guard let library, let page, library.page == page else { return }
      closing = true
      guard enabled else { return }
      capture?()
      if ready, let clip = enclosingScrollView?.contentView {
        library.windowOffset = (page, clip.bounds.minY)
      }
    }
    override func layout() {
      super.layout()
      restore()
    }
    func restore() {
      guard !closing, enabled, ready, let saved = library?.windowOffset, saved.page == page else {
        return
      }
      DispatchQueue.main.async { [weak self] in
        guard let self, let library = self.library, library.page == saved.page,
          !self.closing, self.window != nil, self.ready, self.enabled,
          library.windowOffset?.page == saved.page,
          let scroll = self.enclosingScrollView, let document = scroll.documentView
        else { return }
        let clip = scroll.contentView
        guard clip.bounds.height > 0, document.bounds.height > 0 else { return }
        library.windowOffset = nil
        let target = clip.constrainBoundsRect(
          CGRect(origin: CGPoint(x: clip.bounds.minX, y: saved.y), size: clip.bounds.size))
        clip.scroll(to: target.origin)
        scroll.reflectScrolledClipView(clip)
      }
    }
  }
  static func dismantleNSView(_ view: Marker, coordinator: ()) {
    view.capture = nil
    view.library = nil
  }
  func makeNSView(context: Context) -> Marker { Marker() }
  func updateNSView(_ view: Marker, context: Context) {
    view.library = library
    view.page = page
    view.ready = ready
    view.enabled = enabled
    view.capture = capture
    view.restore()
  }
}
