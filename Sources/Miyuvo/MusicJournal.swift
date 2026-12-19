import SwiftUI
import UniformTypeIdentifiers

struct Moment: Identifiable, Codable {
  var id = UUID()
  var song: Song
  var time: Double
  var text: String?
}
struct Listen: Identifiable, Codable {
  var id = UUID()
  var date = Date()
  var song: Song
  var playlistID: String?
}
extension Library {
  func bookmark(_ song: Song, time: Double, text: String? = nil) {
    guard !song.live, time.isFinite, time >= 0 else { return }
    if data.moments == nil { data.moments = [] }
    if data.moments?.contains(where: {
      $0.song.id == song.id && abs($0.time - time) < 0.4 && $0.text == text
    }) == true {
      return
    }
    data.moments?.insert(Moment(song: song, time: time, text: text), at: 0)
  }
}

struct ListeningMonth {
  var month: Date
  var events: [Listen]
  var days: [Int: [Listen]]
  var calendar: Calendar
  init(date: Date, all: [Listen], calendar: Calendar = .current) {
    self.calendar = calendar
    month = calendar.dateInterval(of: .month, for: date)?.start ?? date
    events = all.filter { calendar.isDate($0.date, equalTo: date, toGranularity: .month) }
    days = Dictionary(grouping: events) { calendar.component(.day, from: $0.date) }
  }
  var leading: Int { (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7 }
  var count: Int { calendar.range(of: .day, in: .month, for: month)?.count ?? 30 }
  // In a tie, use the latest listen so the card and its export always agree.
  private func favorite(by key: KeyPath<Song, String>) -> Song? {
    var totals = [String: Int]()
    for event in events { totals[event.song[keyPath: key], default: 0] += 1 }
    return events.max {
      let lhs = totals[$0.song[keyPath: key], default: 0]
      let rhs = totals[$1.song[keyPath: key], default: 0]
      return lhs == rhs ? $0.date < $1.date : lhs < rhs
    }?.song
  }
  var topArtist: String? { favorite(by: \.artist)?.artist }
  var top: Song? { favorite(by: \.id) }
}

struct MonthlyCard: View {
  let stats: ListeningMonth
  var standalone = false
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast

  private func metric(_ title: String, _ count: Int, _ unit: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title).font(Design.detail).foregroundStyle(.secondary)
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        Text(String(count)).font(.system(size: 27, weight: .semibold)).monospacedDigit()
        Text(unit).foregroundStyle(.secondary)
      }
    }.fixedSize().accessibilityElement(children: .combine)
  }

  @ViewBuilder private var highlights: some View {
    if let song = stats.top {
      let artist = stats.topArtist ?? ""
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 12) {
          Text("常听艺人").font(Design.detail).foregroundStyle(.secondary).fixedSize()
          Text(artist.isEmpty ? "未知艺人" : artist).font(Design.cardTitle)
        }
        HStack(spacing: 12) {
          Text("常听歌曲").font(Design.detail).foregroundStyle(.secondary).fixedSize()
          Text(song.name).font(Design.cardTitle).layoutPriority(1)
          if song.artist != artist && !song.artist.isEmpty {
            Text(song.artist).foregroundStyle(.secondary)
          }
        }
      }.lineLimit(1)
    } else {
      Text("本月暂无播放记录").foregroundStyle(.secondary)
    }
  }

  var body: some View {
    let dark = scheme == .dark
    let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
    let tint = Color(nsColor: .systemBlue)
    VStack(alignment: .leading, spacing: 18) {
      if standalone {
        HStack {
          Text(stats.month.formatted(.dateTime.year().month(.wide)))
          Spacer()
          Label("Miyuvo", systemImage: "waveform")
        }.font(Design.cardTitle).foregroundStyle(.secondary)
      }
      HStack(spacing: 24) {
        HStack(spacing: 34) {
          metric("听歌天数", stats.days.count, "天")
          metric("播放次数", stats.events.count, "次")
        }.fixedSize()
        Divider().frame(height: 42)
        highlights.layoutPriority(1)
        Color.clear.frame(height: 1)
          .overlay(alignment: .trailing) {
            if !stats.events.isEmpty {
              JournalStrings(color: tint.opacity(dark ? 0.48 : 0.34))
                .frame(height: 90).padding(.trailing, -24)
            }
          }
      }
    }
    .padding(.horizontal, 24).padding(.vertical, 20)
    .background {
      LinearGradient(
        colors: [
          .primary.opacity(dark ? 0.055 : 0.028),
          tint.opacity(dark ? 0.072 : 0.04),
          tint.opacity(dark ? 0.14 : 0.095),
        ], startPoint: .leading, endPoint: .trailing
      )
      .background(Color(nsColor: .textBackgroundColor))
    }
    .clipShape(shape)
    .overlay(shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.32 : 0.065)))
  }

  @MainActor static func render(_ stats: ListeningMonth, scheme: ColorScheme) -> CGImage? {
    let card = MonthlyCard(stats: stats, standalone: true).frame(width: 600)
      .environment(\.colorScheme, scheme)
    let renderer = ImageRenderer(content: card)
    renderer.scale = 2
    return renderer.cgImage
  }
}

// A still echo of the player's string visualization, with no audio tap or animation.
private struct JournalStrings: View {
  let color: Color
  var body: some View {
    Canvas { context, size in
      let span = min(440, size.width * 0.75)
      guard span > 100 else { return }
      func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: size.width - span * (1 - x), y: size.height * y)
      }
      let ink = GraphicsContext.Shading.linearGradient(
        Gradient(colors: [color.opacity(0), color, color.opacity(0.65)]),
        startPoint: point(0, 0), endPoint: point(1, 0))
      for i in 0...12 {
        let f = CGFloat(i) / 12
        var path = Path()
        path.move(to: point(0, 0.55 + 0.16 * f))
        path.addCurve(
          to: point(0.48, 0.50 + 0.18 * f),
          control1: point(0.18, 0.05 + 0.32 * f), control2: point(0.28, 0.97 - 0.83 * f))
        path.addCurve(
          to: point(1.03, 0.47 - 0.28 * f),
          control1: point(0.68, 0.03 + 0.94 * f), control2: point(0.82, 0.02 + 0.68 * f))
        context.stroke(path, with: ink, lineWidth: 0.8)
      }
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct MusicJournal: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(Library.self) var lib
  @Environment(Player.self) var player
  @State private var date = Date()
  @State private var day: Int?
  @State private var highlighted: UUID?
  @State private var tab = 0
  @State private var clear = false
  @AppStorage("keepJournal") var keep = true
  let calendar = Calendar.current
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        HStack {
          Text("音乐足迹").font(Design.pageTitle)
          Spacer()
          Picker("查看", selection: $tab) {
            Text("月度回顾").tag(0)
            Text("音乐时刻").tag(1)
            Text("歌词收藏").tag(2)
          }.labelsHidden().pickerStyle(.segmented).fixedSize()
        }
        if tab == 0 {
          let stats = ListeningMonth(date: date, all: lib.data.listens ?? [])
          HStack {
            Glyph("chevron.left", "上个月", 12) { move(-1) }
            Text(stats.month.formatted(.dateTime.year().month(.wide))).font(.headline)
            Glyph("chevron.right", "下个月", 12) { move(1) }.disabled(
              calendar.isDate(date, equalTo: Date(), toGranularity: .month))
            Spacer()
            Button("保存回顾卡片…") { export(stats) }.buttonStyle(ListActionStyle()).disabled(
              stats.events.isEmpty)
            Menu {
              Toggle("在本机记录音乐足迹", isOn: $keep)
              Button("清空足迹…", role: .destructive) { clear = true }
            } label: {
              Image(systemName: "ellipsis")
            }.menuIndicator(.hidden).fixedSize()
          }
          MonthlyCard(stats: stats)
          LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 5) {
            ForEach(100..<107, id: \.self) { n in
              let i = n - 100
              Text(calendar.shortWeekdaySymbols[(calendar.firstWeekday - 1 + i) % 7]).font(.caption)
                .foregroundStyle(.secondary)
            }
            ForEach(200..<(200 + stats.leading), id: \.self) { _ in Color.clear.frame(height: 30) }
            ForEach(1...stats.count, id: \.self) { i in
              let count = stats.days[i]?.count ?? 0
              Button {
                day = day == i ? nil : i
              } label: {
                Text(String(i)).monospacedDigit().frame(maxWidth: .infinity, minHeight: 30)
                  .background(
                    Color.accentColor.opacity(day == i ? 0.24 : count > 0 ? 0.1 : 0),
                    in: RoundedRectangle(cornerRadius: 8))
              }.buttonStyle(.plain).disabled(count == 0).hoverHint("播放 \(count) 次")
            }
          }
          Text(keep ? "仅保留本机最近一万次播放记录，直播除外。" : "已停止记录新的足迹。").foregroundStyle(.secondary).font(
            .callout)
          let entries = day.flatMap { stats.days[$0] } ?? stats.events
          LazyVStack {
            ForEach(entries.reversed()) { event in
              HStack {
                Cover(event.song.art, 5, seed: event.song.coverSeed).frame(width: 34, height: 34)
                Text(event.song.name)
                Text(event.song.artist).foregroundStyle(.secondary)
                Spacer()
                Text(event.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(
                  .secondary)
              }.lineLimit(1).contentShape(Rectangle())
                .padding(.vertical, 3).padding(.horizontal, 6)
                .background(
                  highlighted == event.id ? Color.accentColor.opacity(0.12) : .clear,
                  in: RoundedRectangle(cornerRadius: 7)
                )
                .trackGestures(
                  selected: highlighted == event.id, select: { highlighted = event.id },
                  play: { player.play([event.song]) })
            }
          }
        } else {
          let items = (lib.data.moments ?? []).filter { ($0.text == nil) == (tab == 1) }
          if items.isEmpty {
            ContentUnavailableView(
              tab == 1 ? "按 ⌘B 收藏正在听的片段" : "右键点击歌词即可收藏", systemImage: "bookmark")
          }
          LazyVStack(spacing: 12) {
            ForEach(items) { moment in
              HStack {
                Cover(moment.song.art, 7, seed: moment.song.coverSeed).frame(width: 48, height: 48)
                Button {
                  player.jump(to: moment)
                } label: {
                  VStack(alignment: .leading, spacing: 4) {
                    Text(moment.text ?? moment.song.name).font(.headline)
                    Text(
                      [moment.song.name, moment.song.artist, clock(moment.time)].joined(
                        separator: " · ")
                    ).foregroundStyle(.secondary)
                  }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Glyph("xmark", "移除收藏", 11) { lib.data.moments?.removeAll { $0.id == moment.id } }
              }
            }
          }
        }
      }.padding(.horizontal, 30).padding(.top, Design.pageTop).padding(.bottom, Layout.endSpace)
    }.alert("清空所有音乐足迹？", isPresented: $clear) {
      Button("取消", role: .cancel) {}
      Button("清空", role: .destructive) {
        lib.data.listens = nil
        lib.data.skipped = nil
        day = nil
      }
    } message: {
      Text("保留最近播放、播放次数和收藏的时刻。")
    }
  }
  func move(_ n: Int) {
    date = calendar.date(byAdding: .month, value: n, to: date) ?? date
    day = nil
  }
  @MainActor func export(_ stats: ListeningMonth) {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.png]
    panel.nameFieldStringValue =
      "Miyuvo-" + stats.month.formatted(.dateTime.year().month()) + ".png"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    guard let image = MonthlyCard.render(stats, scheme: scheme),
      let bytes = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else {
      lib.notice = "无法生成回顾卡片。"
      return
    }
    do { try bytes.write(to: url, options: .atomic) } catch {
      lib.notice = error.localizedDescription
    }
  }
}
