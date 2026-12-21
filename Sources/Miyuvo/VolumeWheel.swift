import SwiftUI

extension Player {
  var volumePercent: String { "\(Int((volume * 100).rounded()))%" }
}

struct VolumeScroll {
  private var remainder = 0.0
  private var lastTime: TimeInterval?
  private var tracking = false

  mutating func accepts(
    point: CGPoint, bounds: CGRect, phase: NSEvent.Phase, momentum: NSEvent.Phase
  ) -> Bool {
    // The visible rect of an unclipped SwiftUI background may cover the entire window.
    let inside = bounds.contains(point)
    if phase.contains(.began) {
      self = VolumeScroll()
      tracking = inside
    }
    if !inside || phase.contains(.ended) || phase.contains(.cancelled) { tracking = false }
    return inside && momentum.isEmpty && (phase.isEmpty || tracking)
  }

  // A wheel click is a step. On a trackpad keep sub-step motion within this gesture.
  mutating func percentChange(
    x: CGFloat, y: CGFloat, precise: Bool, inverted: Bool, time: TimeInterval
  ) -> Int {
    guard abs(y) > abs(x), y.isFinite else { return 0 }
    let delta = inverted ? -y : y
    if !precise {
      lastTime = nil
      return delta > 0 ? 3 : -3
    }
    if lastTime.map({ time - $0 > 0.25 }) ?? true || remainder * delta < 0 { remainder = 0 }
    lastTime = time
    remainder += min(36, max(-36, delta))
    let steps = Int(remainder / 6)
    remainder -= Double(steps * 6)
    return steps
  }

  static func adjust(_ volume: Double, by percent: Int) -> Double {
    min(100, max(0, (volume * 100).rounded() + Double(percent))) / 100
  }
}

// A passive background keeps the native button, context menu and slider in charge of clicks.
struct VolumeWheel: NSViewRepresentable {
  let player: Player
  var showsHint = true
  @Environment(\.colorScheme) private var scheme
  @Environment(\.isEnabled) private var enabled

  final class Coordinator {
    let id = UUID()
    var monitor: Any?
    var scroll = VolumeScroll()
    var enabled = false
    var dark = false
    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
  }

  func makeCoordinator() -> Coordinator { Coordinator() }
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    let state = context.coordinator
    state.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) {
      [weak view, weak state, weak player, showsHint] event in
      guard let state, state.enabled, let player, let view, let window = view.window,
        window == event.window, window.attachedSheet == nil, !view.isHiddenOrHasHiddenAncestor,
        event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
      else { return event }
      // Scroll events may stay latched to their starting location after the pointer leaves.
      guard
        state.scroll.accepts(
          point: view.convert(window.mouseLocationOutsideOfEventStream, from: nil),
          bounds: view.bounds, phase: event.phase, momentum: event.momentumPhase)
      else { return event }
      let change = state.scroll.percentChange(
        x: event.scrollingDeltaX, y: event.scrollingDeltaY,
        precise: event.hasPreciseScrollingDeltas, inverted: event.isDirectionInvertedFromDevice,
        time: event.timestamp)
      if change != 0 {
        let volume = VolumeScroll.adjust(player.volume, by: change)
        if player.volume != volume { player.volume = volume }
        if showsHint {
          HintPresenter.shared.enter(
            state.id, "音量 " + player.volumePercent, dark: state.dark, brief: true)
        }
      }
      return nil
    }
    return view
  }
  func updateNSView(_ view: NSView, context: Context) {
    context.coordinator.enabled = enabled
    context.coordinator.dark = scheme == .dark
  }
  static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
    HintPresenter.shared.leave(coordinator.id)
    if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
    coordinator.monitor = nil
  }
}
