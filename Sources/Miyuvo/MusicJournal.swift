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
  var topArtist: String? {
    Dictionary(grouping: events, by: { $0.song.artist }).max { $0.value.count < $1.value.count }?
      .key
  }
  var top: Song? {
    let counts = Dictionary(grouping: events, by: { $0.song.id }).mapValues(\.count)
    return events.max { (counts[$0.song.id] ?? 0) < (counts[$1.song.id] ?? 0) }?.song
  }
}

struct MonthlyCard: View {
  let stats: ListeningMonth
  var body: some View {
    HStack {
      VStack(alignment: .leading, spacing: 9) {
        Text(stats.month.formatted(.dateTime.year().month(.wide)) + "  /  Miyuvo").font(.callout)
        Text("听歌 \(stats.days.count) 天 · 播放 \(stats.events.count) 次").font(.title.bold())
        if let artist = stats.topArtist { Text("常听艺人  " + artist).lineLimit(1) }
        if let song = stats.top { Text("最常听  " + song.name + "  ·  " + song.artist).lineLimit(1) }
      }
      Spacer()
      Image(systemName: "waveform").font(.system(size: 56, weight: .ultraLight)).opacity(0.7)
    }.foregroundStyle(.white).padding(24).background(
      LinearGradient(
        colors: [
          Color(red: 0.17, green: 0.24, blue: 0.31), Color(red: 0.31, green: 0.51, blue: 0.53),
        ], startPoint: .topLeading, endPoint: .bottomTrailing),
      in: RoundedRectangle(cornerRadius: 18))
  }
}
struct MusicJournal: View {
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
    let renderer = ImageRenderer(content: MonthlyCard(stats: stats).frame(width: 600))
    renderer.scale = 2
    guard let image = renderer.cgImage,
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
