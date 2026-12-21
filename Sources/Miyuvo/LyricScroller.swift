import SwiftUI

// Browsing can last indefinitely. The indicator only follows recent manual input.
@MainActor @Observable final class LyricScrollActivity {
  private(set) var scrolling = false
  private(set) var hovering = false
  private(set) var dragging = false
  var visible: Bool { scrolling || hovering || dragging }

  @ObservationIgnored private var pending: Task<Void, Never>?
  @ObservationIgnored private var deadline = ContinuousClock.now

  func scrolled() {
    if !scrolling { scrolling = true }
    deadline = .now + .milliseconds(950)
    // One timer for the entire gesture, including momentum.
    guard pending == nil else { return }
    pending = Task { [weak self] in
      while let end = self?.deadline, end > .now {
        do { try await Task.sleep(until: end, clock: .continuous) } catch { return }
      }
      guard !Task.isCancelled else { return }
      self?.scrolling = false
      self?.pending = nil
    }
  }

  func setHovering(_ value: Bool) {
    if hovering != value { hovering = value }
  }

  func setDragging(_ value: Bool) {
    dragging = value
    if !value { scrolled() }
  }

  func reset() {
    pending?.cancel()
    pending = nil
    dragging = false
    hovering = false
    scrolling = false
  }
}

// Keep the system scroller's hit area, dragging, paging and accessibility.
final class LyricScroller: NSScroller {
  // Use a dedicated lane. The system overlay fades the track separately from the knob.
  override class var isCompatibleWithOverlayScrollers: Bool { false }

  weak var activity: LyricScrollActivity?

  override func hitTest(_ point: NSPoint) -> NSView? {
    activity?.visible == true ? super.hitTest(point) : nil
  }

  override func trackKnob(with event: NSEvent) {
    activity?.setDragging(true)
    needsDisplay = true
    defer {
      activity?.setDragging(false)
      needsDisplay = true
    }
    super.trackKnob(with: event)
  }

  private var expanded: Bool {
    activity?.hovering == true || activity?.dragging == true
  }

  private var tracking: NSTrackingArea?

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
      owner: self, userInfo: nil)
    addTrackingArea(area)
    tracking = area
  }

  override func mouseEntered(with event: NSEvent) {
    super.mouseEntered(with: event)
    activity?.setHovering(true)
    needsDisplay = true
  }

  override func mouseExited(with event: NSEvent) {
    super.mouseExited(with: event)
    activity?.setHovering(false)
    needsDisplay = true
  }

  // Keep the native visible fraction. Only very long documents need a larger grip.
  override var knobProportion: CGFloat {
    get { super.knobProportion }
    set {
      let height = bounds.height
      guard height > 0, newValue < 1 else {
        super.knobProportion = newValue
        return
      }
      super.knobProportion = max(min(0.2, 34 / height), newValue)
    }
  }

  override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {
    drawCapsule(in: slotRect, width: expanded ? 7 : 3, opacity: expanded ? 0.085 : 0.045)
  }

  override func drawKnob() {
    let engaged = expanded || hitPart == .knob
    let highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    let opacity: CGFloat = highContrast ? 0.68 : (engaged ? 0.43 : 0.25)
    drawCapsule(in: rect(for: .knob), width: engaged ? 7 : 4, opacity: opacity)
  }

  private func drawCapsule(in slot: NSRect, width: CGFloat, opacity: CGFloat) {
    let rect = NSRect(
      x: (slot.midX - width / 2).rounded(), y: slot.minY,
      width: width, height: slot.height)
    NSColor.labelColor.withAlphaComponent(opacity).setFill()
    NSBezierPath(roundedRect: rect, xRadius: width / 2, yRadius: width / 2).fill()
  }
}

// The marker lives inside the lyric document, so no other scroll view is changed.
struct LyricScrollMarker: NSViewRepresentable {
  let activity: LyricScrollActivity
  let onBrowse: () -> Void

  final class Marker: NSView {
    weak var activity: LyricScrollActivity?
    var onBrowse: (() -> Void)?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      NotificationCenter.default.removeObserver(self)
      guard window != nil, let scroll = enclosingScrollView else { return }
      if !(scroll.verticalScroller is LyricScroller) {
        scroll.verticalScroller = LyricScroller(frame: NSRect(x: 0, y: 0, width: 15, height: 100))
      }
      (scroll.verticalScroller as? LyricScroller)?.activity = activity
      NotificationCenter.default.addObserver(
        self, selector: #selector(browse), name: NSScrollView.didLiveScrollNotification,
        object: scroll)
    }

    @objc private func browse() {
      activity?.scrolled()
      onBrowse?()
    }
  }

  func makeNSView(context: Context) -> Marker {
    let marker = Marker()
    marker.activity = activity
    return marker
  }
  func updateNSView(_ view: Marker, context: Context) { view.onBrowse = onBrowse }
}
