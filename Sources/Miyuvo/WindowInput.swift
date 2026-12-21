import Carbon.HIToolbox
import SwiftUI

struct WindowInput: NSViewRepresentable {
  let library: Library
  let player: Player

  static func skipDirection(keyCode: Int, flags: NSEvent.ModifierFlags) -> Player.Skip? {
    guard flags.intersection([.command, .control, .option, .shift]).isEmpty else { return nil }
    switch keyCode {
    case kVK_LeftArrow: return .backward
    case kVK_RightArrow: return .forward
    default: return nil
    }
  }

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
      [weak state, weak view, weak library, weak player] e in
      guard let state, let library, let w = view?.window, w == e.window, w.attachedSheet == nil,
        !(w.firstResponder is NSTextView)
      else { return e }
      if library.listening { library.wakeControls() }
      if e.type == .keyDown {
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if let direction = Self.skipDirection(keyCode: Int(e.keyCode), flags: flags),
          w.isKeyWindow, !(w.firstResponder is NSControl), library.searchFocus.active == nil,
          !library.showCreate, !library.showSources, let player, player.canSeek
        {
          player.skip(direction)
          return nil
        }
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
