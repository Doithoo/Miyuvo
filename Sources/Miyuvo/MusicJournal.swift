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
  var uniqueSongs: Int { Set(events.map(\.song.id)).count }
  var weekdays: [String] {
    let symbols = calendar.veryShortStandaloneWeekdaySymbols
    return (0..<7).map { symbols[(calendar.firstWeekday - 1 + $0) % 7] }
  }
  var weeks: Int { (leading + count + 6) / 7 }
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

enum MonthlyCard {
  @MainActor static func render(_ stats: ListeningMonth, scheme: ColorScheme) -> CGImage? {
    let card = VStack(alignment: .leading, spacing: 20) {
      HStack {
        Text(stats.month.formatted(.dateTime.year().month(.wide)))
        Spacer()
        HStack(spacing: 5) {
          Color.secondary.frame(width: 18, height: 18).mask { SoloMark() }
          Text("Miyuvo")
        }
      }.font(Design.cardTitle).foregroundStyle(.secondary)
      MonthHighlights(stats: stats, width: 540).frame(height: 184)
    }
    .padding(30).frame(width: 600)
    .background(Color(nsColor: .textBackgroundColor))
    .environment(\.colorScheme, scheme)
    let renderer = ImageRenderer(content: card)
    renderer.scale = 2
    return renderer.cgImage
  }
}

private struct MonthHighlights: View {
  let stats: ListeningMonth
  let width: CGFloat
  private var compact: Bool { width < 455 }
  private var side: CGFloat { compact ? 104 : min(208, width * 0.32) }

  private func metric(_ count: Int, _ title: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(String(count)).font(.system(size: compact ? 21 : 24, weight: .semibold))
        .monospacedDigit()
      Text(title).font(Design.detail).foregroundStyle(.secondary)
    }.fixedSize().accessibilityElement(children: .combine)
  }

  private var metrics: some View {
    HStack(spacing: compact ? 28 : 34) {
      metric(stats.days.count, "听歌天数")
      metric(stats.uniqueSongs, "歌曲数")
      metric(stats.events.count, "播放次数")
    }
  }

  private func title(_ song: Song) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("最常听的歌").font(Design.detail).foregroundStyle(.secondary).padding(.bottom, 2)
      Text(song.name).font(.system(size: compact ? 20 : 26, weight: .bold))
        .hoverHint(song.name)
      let artist = song.artist.isEmpty ? "未知艺人" : song.artist
      Text(artist).font(.system(size: 15)).foregroundStyle(.secondary).hoverHint(artist)
      if let favorite = stats.topArtist, !favorite.isEmpty, favorite != song.artist {
        Text("常听艺人 · \(favorite)").font(Design.detail).foregroundStyle(.secondary)
          .hoverHint(favorite)
      }
    }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
  }

  var body: some View {
    if let song = stats.top {
      VStack(alignment: .leading, spacing: 24) {
        HStack(spacing: compact ? 16 : 28) {
          Cover(song.art, compact ? 10 : 14, seed: song.coverSeed)
            .frame(width: side, height: side)
            .shadow(color: .black.opacity(0.13), radius: 9, y: 4)
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 22) {
            title(song)
            if !compact { metrics }
          }
        }
        if compact { metrics }
      }
    } else {
      ContentUnavailableView("这个月还没有播放记录", systemImage: "music.note")
    }
  }
}

private struct JournalDay: View {
  let number: Int
  let count: Int
  let today: Bool
  @Binding var selection: Int?
  @State private var hover = false
  @Environment(\.navigationBlue) private var blue
  private var selected: Bool { selection == number }

  var body: some View {
    let label = "\(number) 日，播放 \(count) 次"
    if count > 0 {
      Button {
        selection = selected ? nil : number
      } label: {
        Text(String(number)).fontWeight(.medium)
          .foregroundStyle(selected ? Color.white : today ? blue : .primary)
          .frame(width: 27, height: 27)
          .background(
            selected ? Color.accentColor : Color.primary.opacity(hover ? 0.07 : 0), in: Circle()
          )
          .overlay(alignment: .bottom) {
            if !selected { Circle().fill(blue).frame(width: 4, height: 4).offset(y: 1) }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .contentShape(Rectangle())
      }.buttonStyle(.plain).onHover { hover = $0 }
        .accessibilityLabel(label).accessibilityAddTraits(selected ? .isSelected : [])
        .hoverHint(selected ? "查看整月" : "播放 \(count) 次")
    } else {
      Text(String(number)).foregroundStyle(today ? blue : Color.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel(label)
    }
  }
}

private struct JournalCalendar: View {
  let stats: ListeningMonth
  @Binding var date: Date
  @Binding var day: Int?

  private func move(_ months: Int) {
    date = stats.calendar.date(byAdding: .month, value: months, to: stats.month) ?? date
    day = nil
  }

  var body: some View {
    let now = Date()
    let current = stats.calendar.isDate(stats.month, equalTo: now, toGranularity: .month)
    let today = current ? stats.calendar.component(.day, from: now) : nil
    VStack(spacing: 0) {
      HStack(spacing: 2) {
        Text(stats.month.formatted(.dateTime.year().month(.wide))).font(.headline)
        Spacer()
        Glyph("chevron.left", "上个月", 12) { move(-1) }
        Button("本月") {
          date = now
          day = nil
        }
        .buttonStyle(.plain).font(Design.detail).disabled(current && day == nil)
        Glyph("chevron.right", "下个月", 12) { move(1) }.disabled(current)
      }.padding(.leading, 10).padding(.trailing, 4).padding(.bottom, 9)
      let weekdays = stats.weekdays
      HStack(spacing: 0) {
        ForEach(0..<7, id: \.self) { i in
          Text(weekdays[i]).font(.caption).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
        }
      }.padding(.bottom, 5)
      let leading = stats.leading
      let count = stats.count
      VStack(spacing: 0) {
        ForEach(0..<stats.weeks, id: \.self) { row in
          HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { column in
              let n = row * 7 + column - leading + 1
              if n > 0 && n <= count {
                JournalDay(
                  number: n, count: stats.days[n]?.count ?? 0, today: n == today, selection: $day)
              } else {
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
              }
            }
          }
        }
      }.frame(height: 180)
    }.monospacedDigit()
  }
}

enum JournalTab: String, CaseIterable {
  case month = "月度回顾"
  case moments = "音乐时刻"
  case lyrics = "歌词收藏"

  func items(in moments: [Moment]) -> [Moment] {
    switch self {
    case .month: []
    case .moments: moments.filter { $0.text == nil }
    case .lyrics: moments.filter { $0.text != nil }
    }
  }

  @MainActor var emptyState: MusicEmptyState? {
    switch self {
    case .month: nil
    case .moments:
      MusicEmptyState(
        symbol: "bookmark", title: "还没有收藏的音乐时刻", hint: "听歌时按 ⌘B，收藏当前时刻。")
    case .lyrics:
      MusicEmptyState(
        symbol: Design.lyricsSymbol, title: "还没有收藏的歌词", hint: "右键点击歌词，选择「收藏这句歌词」。")
    }
  }
}

struct MusicJournal: View {
  let paneWidth: CGFloat
  @Environment(\.colorScheme) private var scheme
  @Environment(Library.self) var lib
  @Environment(Player.self) var player
  @State private var date = Date()
  @State private var day: Int?
  @State private var highlighted: UUID?
  @State private var tab = JournalTab.month
  @State private var clear = false
  @AppStorage("rememberScroll") private var rememberScroll = true

  init(paneWidth: CGFloat, saved: (tab: JournalTab, date: Date, day: Int?)? = nil) {
    self.paneWidth = paneWidth
    if let saved {
      _tab = State(initialValue: saved.tab)
      _date = State(initialValue: saved.date)
      _day = State(initialValue: saved.day)
    }
  }
  @AppStorage("keepJournal") var keep = true
  var body: some View {
    let items = tab.items(in: lib.data.moments ?? [])
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        HStack {
          Text("音乐足迹").font(Design.pageTitle)
          Spacer()
          Picker("查看", selection: $tab) {
            ForEach(JournalTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }.labelsHidden().pickerStyle(.segmented).fixedSize()
        }
        if tab == .month {
          let stats = ListeningMonth(date: date, all: lib.data.listens ?? [])
          let width = paneWidth - 60
          let calendarWidth = min(302, max(245, width * 0.32))
          let gap: CGFloat = width < 780 ? 18 : 36
          HStack(spacing: gap) {
            MonthHighlights(stats: stats, width: width - calendarWidth - 2 * gap - 1)
              .frame(maxWidth: .infinity, alignment: .leading)
            Divider().padding(.vertical, 8)
            JournalCalendar(stats: stats, date: $date, day: $day)
              .frame(width: calendarWidth)
          }.padding(.vertical, 8)
          Divider()
          if !keep {
            Label("已停止记录新的足迹", systemImage: "pause.circle").foregroundStyle(.secondary)
          }
          let entries = day.flatMap { stats.days[$0] } ?? stats.events
          HStack(spacing: 8) {
            Text("播放记录").font(Design.sectionTitle)
            if let day {
              Button {
                self.day = nil
              } label: {
                HStack(spacing: 5) {
                  Text("\(day) 日 · \(entries.count) 次")
                  Image(systemName: "xmark.circle.fill")
                }.foregroundStyle(.secondary)
              }.buttonStyle(.plain).controlHint("查看整月")
            }
            Spacer()
            Button {
              export(stats)
            } label: {
              Label("保存月度回顾", systemImage: "square.and.arrow.down")
            }.buttonStyle(.plain).font(Design.detail).foregroundStyle(.secondary)
              .disabled(stats.events.isEmpty).controlHint("保存回顾卡片…")
            MoreActions("足迹选项") {
              Toggle("在本机记录音乐足迹", isOn: $keep)
              Text("仅保留本机最近一万次播放记录，直播除外。")
              Divider()
              Button("清空足迹…", role: .destructive) { clear = true }
            }
          }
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
        } else if !items.isEmpty {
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
      }.padding(.horizontal, Layout.inset(paneWidth)).padding(.top, Design.pageTop).padding(
        .bottom, Layout.endSpace
      ).background {
        WindowOffset(page: .memories, ready: true, enabled: rememberScroll) {
          lib.windowJournal = (tab, date, day)
        }
      }
    }.overlay {
      if items.isEmpty { tab.emptyState?.allowsHitTesting(false) }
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
