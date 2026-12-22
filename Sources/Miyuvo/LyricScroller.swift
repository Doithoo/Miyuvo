import SwiftUI

// The scroll indicator fades before the lyrics resume following playback.
@MainActor @Observable final class LyricScrollActivity {
  private(set) var browsing = false
  private(set) var scrolling = false
  private(set) var hovering = false
  private(set) var dragging = false
  var visible: Bool { scrolling || hovering || dragging }

  @ObservationIgnored private var tracking = false
  @ObservationIgnored private var returnAllowed = false
  private let fade = IdleTimer(delay: .milliseconds(950))
  private let resume: IdleTimer

  init(idleDelay: Duration = .seconds(3)) {
    resume = IdleTimer(delay: idleDelay)
  }

  func scrolled() {
    if !browsing { browsing = true }
    if !scrolling { scrolling = true }
    fade.extend { [weak self] in self?.scrolling = false }
    updateReturn()
  }

  func setHovering(_ value: Bool) {
    if hovering != value { hovering = value }
  }

  func setDragging(_ value: Bool) {
    dragging = value
    if !value && browsing { scrolled() } else { updateReturn() }
  }

  func setTracking(_ value: Bool) {
    tracking = value
    updateReturn()
  }

  func setReturnAllowed(_ value: Bool) {
    guard value != returnAllowed else { return }
    returnAllowed = value
    updateReturn()
  }

  private func updateReturn() {
    guard browsing, returnAllowed, !tracking, !dragging else {
      resume.cancel()
      return
    }
    resume.extend { [weak self] in self?.returnToCurrent() }
  }

  func returnToCurrent() {
    resume.cancel()
    fade.cancel()
    browsing = false
    scrolling = false
  }

  func reset() {
    returnToCurrent()
    tracking = false
    dragging = false
    hovering = false
  }

  // Legacy wheels have no start/end pair. Extend one deadline across all ticks.
  @MainActor private final class IdleTimer {
    let delay: Duration
    private var deadline = ContinuousClock.now
    private var task: Task<Void, Never>?

    init(delay: Duration) { self.delay = delay }

    func extend(_ action: @escaping () -> Void) {
      deadline = .now + delay
      guard task == nil else { return }
      task = Task { [weak self] in
        while let end = self?.deadline, end > .now {
          do { try await Task.sleep(until: end, clock: .continuous) } catch { return }
        }
        guard let self, !Task.isCancelled else { return }
        self.task = nil
        action()
      }
    }

    func cancel() {
      task?.cancel()
      task = nil
    }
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

  final class Marker: NSView {
    weak var activity: LyricScrollActivity?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      NotificationCenter.default.removeObserver(self)
      guard window != nil, let scroll = enclosingScrollView else { return }
      if !(scroll.verticalScroller is LyricScroller) {
        scroll.verticalScroller = LyricScroller(frame: NSRect(x: 0, y: 0, width: 15, height: 100))
      }
      (scroll.verticalScroller as? LyricScroller)?.activity = activity
      NotificationCenter.default.addObserver(
        self, selector: #selector(start), name: NSScrollView.willStartLiveScrollNotification,
        object: scroll)
      NotificationCenter.default.addObserver(
        self, selector: #selector(browse), name: NSScrollView.didLiveScrollNotification,
        object: scroll)
      NotificationCenter.default.addObserver(
        self, selector: #selector(end), name: NSScrollView.didEndLiveScrollNotification,
        object: scroll)
    }

    @objc private func start() { activity?.setTracking(true) }
    @objc private func browse() { activity?.scrolled() }
    @objc private func end() { activity?.setTracking(false) }
  }

  func makeNSView(context: Context) -> Marker {
    let marker = Marker()
    marker.activity = activity
    return marker
  }
  func updateNSView(_ view: Marker, context: Context) {}
}
