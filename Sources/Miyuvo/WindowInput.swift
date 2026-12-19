import SwiftUI

struct WindowInput: NSViewRepresentable {
  let library: Library
  final class Coordinator {
    var monitor: Any?
    var x: CGFloat = 0
    var y: CGFloat = 0
    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
  }
  func makeCoordinator() -> Coordinator { Coordinator() }
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    let state = context.coordinator
    state.monitor = NSEvent.addLocalMonitorForEvents(matching: [
      .scrollWheel, .swipe, .keyDown, .mouseMoved, .leftMouseDown, .leftMouseDragged,
      .rightMouseDown,
    ]) {
      [weak state, weak view, weak library] e in
      guard let state, let library, let w = view?.window, w == e.window, w.attachedSheet == nil,
        !(w.firstResponder is NSTextView)
      else { return e }
      if library.listening { library.wakeControls() }
      if e.type == .keyDown {
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let redo = flags == [.command, .shift]
        if flags == .command || redo, e.charactersIgnoringModifiers?.lowercased() == "z",
          (redo ? library.redoLabel : library.undoLabel) != nil
        {
          library.restoreLists(redo: redo)
          return nil
        }
        return e
      }
      guard !library.listening, !library.showSources else { return e }
      if e.type == .swipe {
        if e.deltaX > 0 { library.back() } else if e.deltaX < 0 { library.forward() }
      } else if e.type == .scrollWheel && e.hasPreciseScrollingDeltas && e.momentumPhase.isEmpty {
        if e.phase == .began {
          state.x = 0
          state.y = 0
        }
        state.x += e.scrollingDeltaX
        state.y += abs(e.scrollingDeltaY)
        if e.phase == .ended, abs(state.x) > 135, abs(state.x) > state.y * 3 {
          if state.x > 0 { library.back() } else { library.forward() }
          state.x = 0
        }
      }
      return e
    }
    return view
  }
  func updateNSView(_ view: NSView, context: Context) {}
}
