import SwiftUI

// Keep the system scroller's hit area, dragging, paging and accessibility.
final class LyricScroller: NSScroller {
  override class var isCompatibleWithOverlayScrollers: Bool { true }

  private var hovering = false {
    didSet { needsDisplay = true }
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
    hovering = true
  }

  override func mouseExited(with event: NSEvent) {
    super.mouseExited(with: event)
    hovering = false
  }

  // Apply the same bounds to the draggable knob and its rendering.
  override var knobProportion: CGFloat {
    get { super.knobProportion }
    set {
      let height = bounds.height
      guard height > 0, newValue < 1 else {
        super.knobProportion = newValue
        return
      }
      super.knobProportion = min(0.20, min(88 / height, max(32 / height, newValue)))
    }
  }

  override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {
    guard hovering else { return }
    drawCapsule(in: slotRect, width: 6, opacity: 0.055)
  }

  override func drawKnob() {
    let engaged = hovering || hitPart == .knob
    let highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    let opacity: CGFloat = highContrast ? 0.68 : (engaged ? 0.46 : 0.22)
    drawCapsule(in: rect(for: .knob), width: engaged ? 6 : 4, opacity: opacity)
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
  let onBrowse: () -> Void

  final class Marker: NSView {
    var onBrowse: (() -> Void)?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      NotificationCenter.default.removeObserver(self)
      guard window != nil, let scroll = enclosingScrollView else { return }
      if !(scroll.verticalScroller is LyricScroller) {
        scroll.verticalScroller = LyricScroller(frame: NSRect(x: 0, y: 0, width: 15, height: 100))
      }
      NotificationCenter.default.addObserver(
        self, selector: #selector(browse), name: NSScrollView.didLiveScrollNotification,
        object: scroll)
    }

    @objc private func browse() { onBrowse?() }
  }

  func makeNSView(context: Context) -> Marker { Marker() }
  func updateNSView(_ view: Marker, context: Context) { view.onBrowse = onBrowse }
}
