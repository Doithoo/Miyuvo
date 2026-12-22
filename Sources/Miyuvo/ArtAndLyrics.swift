import SwiftUI

enum Design {
  static let lyricsSymbol = "captions.bubble"
  static let listeningToolSize: CGFloat = 15
  static let listeningToolColor = Color(nsColor: .labelColor)
  static let pageTitle = Font.system(size: 23, weight: .bold)
  static let coverRadius: CGFloat = 9
  static let sectionTitle = Font.system(size: 17, weight: .semibold)
  static let cardTitle = Font.system(size: 13, weight: .medium)
  static let detail = Font.system(size: 12)
  static let pageTop: CGFloat = 18
  static let gridGap: CGFloat = 20
  static let hover = Animation.easeOut(duration: 0.16)
}

struct AlbumPrint: View {
  let name: String
  var recordLabel = false

  static func hue(for name: String) -> Double {
    let seed = name.utf8.reduce(71) { ($0 &* 31) &+ Int($1) }
    return Double(seed.magnitude % 360) / 360
  }

  var body: some View {
    let hue = Self.hue(for: name)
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
        Image(systemName: "music.note")
          .font(.system(size: side * (recordLabel ? 0.18 : 0.26), weight: .light))
          .foregroundStyle(.white.opacity(0.92))
          .offset(y: recordLabel ? -side * 0.25 : 0)
      }
    }.clipped()
  }
}

struct WordCue: Equatable {
  var time: Double
  var text: String
  // YRC absolute and decoded KRC relative word timings. Ignore incomplete markup.
  static func convert(_ raw: String) -> String? {
    guard raw.hasPrefix("["), let end = raw.firstIndex(of: "]") else { return nil }
    let parts = raw.dropFirst().prefix(while: { $0 != "]" }).split(separator: ",")
    guard parts.count == 2, let start = Int(parts[0]), (0...86_400_000).contains(start),
      Int(parts[1]) != nil
    else { return nil }
    let body = raw[raw.index(after: end)...]
    let relative = body.first == "<"
    guard relative || body.first == "(" else { return nil }
    func stamp(_ ms: Int) -> String {
      String(format: "%02d:%02d.%03d", ms / 60000, (ms / 1000) % 60, ms % 1000)
    }
    var result = "[" + stamp(start) + "]"
    var last = start
    for fragment in body.split(separator: relative ? "<" : "(") {
      guard let split = fragment.firstIndex(of: relative ? ">" : ")") else { return nil }
      let nums = fragment[..<split].split(separator: ",")
      guard nums.count == 3, let ms = Int(nums[0]), (0...86_400_000).contains(ms),
        Int(nums[1]) != nil
      else { return nil }
      let absolute = ms + (relative ? start : 0)
      guard absolute >= last else { return nil }
      last = absolute
      result += "<" + stamp(absolute) + ">" + String(fragment[fragment.index(after: split)...])
    }
    return result
  }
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
  @State private var sung = 0

  private struct Timing: Equatable {
    let cues: [WordCue]
    let elapsed, delay, rate: Double
  }

  var body: some View {
    if active && !line.cues.isEmpty {
      // Resynchronize on transport updates (including a seek within this line).
      // Between updates, sleep until a word changes instead of redrawing at 25 Hz.
      let running = player.playing && player.visualsVisible && !player.waiting
      let timing = Timing(
        cues: line.cues, elapsed: player.progress.elapsed, delay: player.delay,
        rate: running ? player.speed : 0)
      line.cues.indices.reduce(Text("")) { text, i in
        text + Text(line.cues[i].text).foregroundColor(i < sung ? .primary : .secondary)
      }
      .task(id: timing) {
        while !Task.isCancelled {
          let time = (running ? player.preciseTime : timing.elapsed) - timing.delay
          let count = timing.cues.firstIndex { $0.time > time } ?? timing.cues.count
          if count != sung { sung = count }
          guard count < timing.cues.count, timing.rate > 0 else { return }
          let wait = (timing.cues[count].time - time) / timing.rate
          try? await Task.sleep(for: .seconds(min(1, max(0.016, wait))))
        }
      }
    } else {
      Text(line.original)
    }
  }
}
