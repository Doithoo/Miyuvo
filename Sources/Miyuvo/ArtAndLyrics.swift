import SwiftUI

enum Design {
  static let pageTitle = Font.system(size: 23, weight: .bold)
  static let coverRadius: CGFloat = 9
  static let sectionTitle = Font.system(size:17,weight:.semibold)
  static let cardTitle = Font.system(size:13,weight:.medium)
  static let detail = Font.system(size:12)
  static let pageTop:CGFloat = 18
  static let gridGap:CGFloat = 20
  static let hover = Animation.easeOut(duration: 0.16)
}

struct AlbumPrint: View {
  let name: String
  var body: some View {
    let seed = name.utf8.reduce(71) { ($0 &* 31) &+ Int($1) }
    let hue = Double(seed.magnitude % 360) / 360
    GeometryReader { g in
      let side = min(g.size.width, g.size.height)
      ZStack {
        LinearGradient(
          colors: [
            Color(hue: hue, saturation: 0.32, brightness: 0.84),
            Color(
              hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.52,
              brightness: 0.42),
          ], startPoint: .topLeading, endPoint: .bottomTrailing)
        ForEach(0..<6) { i in
          Circle().stroke(.white.opacity(0.19), lineWidth: max(0.7, side / 120))
            .frame(width: side * (0.36 + 0.14 * CGFloat(i))).offset(x: side * 0.23, y: side * 0.23)
        }
        Image(systemName: "music.note").font(.system(size: side * 0.26, weight: .light))
          .foregroundStyle(.white.opacity(0.92))
      }
    }.clipped()
  }
}

struct WordCue: Equatable {
  var time: Double
  var text: String
  static func parse(_ text: String, offset: Double) -> [WordCue] {
    guard text.contains("<") else { return [] }
    var result = [WordCue]()
    for part in text.split(separator: "<", omittingEmptySubsequences: false).dropFirst() {
      guard let end = part.firstIndex(of: ">") else { return [] }
      let fields = part[..<end].split(separator: ":")
      guard fields.count == 2, let m = Int(fields[0]), m >= 0, let s = Double(fields[1]),
        (0..<60).contains(s)
      else { return [] }
      let time = max(0, Double(m) * 60 + s - offset)
      if let last = result.last, time < last.time { return [] }
      result.append(WordCue(time: time, text: String(part[part.index(after: end)...])))
    }
    if let prefix = text.split(separator: "<", omittingEmptySubsequences: false).first,
      !prefix.isEmpty, !result.isEmpty
    {
      result.insert(WordCue(time: 0, text: String(prefix)), at: 0)
    }
    return result
  }
}
struct LyricText: View {
  let line: Line
  let active: Bool
  @Environment(Player.self) var player
  var body: some View {
    if active && !line.cues.isEmpty {
      let time = player.progress.elapsed - player.delay
      line.cues.reduce(Text("")) {
        $0 + Text($1.text).foregroundColor(time >= $1.time ? .primary : .secondary)
      }
    } else {
      Text(line.original)
    }
  }
}

struct ScrollObserver: NSViewRepresentable {
  var scrolled: () -> Void
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    context.coordinator.token = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) {
      [weak view] event in
      if let view, let window = view.window, window == event.window,
        view.bounds.contains(view.convert(event.locationInWindow, from: nil)),
        abs(event.scrollingDeltaY) > 0
      {
        scrolled()
      }
      return event
    }
    return view
  }
  func updateNSView(_ view: NSView, context: Context) {}
  class Coordinator {
    var token: Any?
    deinit { if let token { NSEvent.removeMonitor(token) } }
  }
  func makeCoordinator() -> Coordinator { Coordinator() }
}
