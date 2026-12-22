import SwiftUI

enum SelectionMix: String, CaseIterable {
  case frequent = "最近常听"
  case daily = "今日漫游"
  case rediscover = "久未听见"
  case new = "收藏后未听"
  case mood = "此刻心情"
  static let initial = allCases.map(\.rawValue).joined(separator: ",")
}
extension CollectionData {
  func selected(
    _ mix: SelectionMix, downloads: [Song], day: Date = Date(), scene: Mix? = nil,
    available: Set<String>? = nil
  ) -> [Song] {
    func allowed(_ song: Song) -> Bool { !song.live && (available?.contains(song.id) ?? true) }
    let recentIDs = Set(recent.prefix(30).map(\.id))
    switch mix {
    case .frequent:
      let month = (listens ?? []).filter {
        day.timeIntervalSince($0.date) < 30 * 86400 && $0.date <= day
      }
      if !month.isEmpty {
        let groups = Dictionary(grouping: month, by: { $0.song.id })
        return groups.values.compactMap(\.last).sorted {
          let a = groups[$0.song.id]?.count ?? 0
          let b = groups[$1.song.id]?.count ?? 0
          return a == b ? $0.date > $1.date : a > b
        }.map(\.song).filter(allowed)
      }
      return recent.filter(allowed).sorted { plays($0) > plays($1) }
    case .new:
      let known = Set(recent.map(\.id) + (listens ?? []).map { $0.song.id })
      return likes.filter { allowed($0) && plays($0) == 0 && !known.contains($0.id) }
    case .rediscover:
      let last = Dictionary((listens ?? []).map { ($0.song.id, $0.date) }, uniquingKeysWith: max)
      let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: day) ?? day
      return likes.filter { song in
        allowed(song) && last[song.id].map { $0 < cutoff } == true
      }.sorted { (last[$0.id] ?? day) < (last[$1.id] ?? day) }
    case .daily, .mood:
      let eligible = tracks(in: Playlist(name: "", rule: SmartRule()), downloads: downloads).filter(
        allowed)
      let style = mix == .mood ? scene ?? Mix.byTime(day) : nil
      let preferences = Set((recent.prefix(30) + likes.prefix(50)).compactMap(\.genre))
      let styles = style?.keywords ?? []
      let seed = Calendar.current.ordinality(of: .day, in: .era, for: day) ?? 0
      let liked = Set(likes.map(\.id))
      let artists = Set((recent.prefix(20) + likes.prefix(30)).map(\.artist))
      let ranked = eligible.map { song -> (Song, Int) in
        let value = song.id.utf8.reduce(seed) { ($0 &* 16_777_619) ^ Int($1) }
        var score = Int(((value &* 1_103_515_245) >> 12).magnitude % 100)
        if liked.contains(song.id) { score += 15 }
        if artists.contains(song.artist) { score += 25 }
        if let genre = song.genre, preferences.contains(genre) { score += 20 }
        if let style {
          let text = [song.name, song.album, song.genre ?? ""].joined(separator: " ").lowercased()
          if styles.contains(where: { text.contains($0) }) { score += 140 }
          score += Int((value ^ Int(style.id.utf8.first ?? 1)) & 31)
        }
        if (skipped?[song.id] ?? 0) > 1 { score -= 45 }
        if recentIDs.contains(song.id) { score -= 20 }
        return (song, score)
      }.sorted { $0.1 > $1.1 }
      var result = [Song]()
      for (song, _) in ranked {
        if !result.contains(where: { Recording.same($0, song) }) { result.append(song) }
        if result.count == 30 { break }
      }
      return result
    }
  }
}

enum HomePart: String, CaseIterable {
  case listening = "继续收听"
  case personal = "为你精选"
  case lists = "热门歌单"
  case charts = "热门榜单"
  case mood = "按场景听"
  static let initial = allCases.map(\.rawValue).joined(separator: ",")
  static func ordered(_ setting: String) -> [Self] {
    var seen = Set<Self>()
    return setting.split(separator: ",").compactMap { Self(rawValue: String($0)) }.filter {
      seen.insert($0).inserted
    }
  }
}
struct HomeSettings: View {
  @AppStorage("personalCards") var cards = SelectionMix.initial
  @AppStorage("homeSections") var sections = HomePart.initial
  var body: some View {
    DisclosureGroup("自定义主页") {
      let active = HomePart.ordered(sections)
      ForEach(active + HomePart.allCases.filter { !active.contains($0) }, id: \.self) { key in
        HStack {
          Toggle(
            key.rawValue,
            isOn: Binding(
              get: { active.contains(key) },
              set: { on in
                let next = on ? active + [key] : active.filter { $0 != key }
                if !next.isEmpty { sections = next.map(\.rawValue).joined(separator: ",") }
              })
          ).toggleStyle(.checkbox)
          Spacer()
          if let i = active.firstIndex(of: key), i > 0 {
            Button("上移") {
              var items = active
              items.swapAt(i, i - 1)
              sections = items.map(\.rawValue).joined(separator: ",")
            }
          }
        }
      }
      DisclosureGroup("为你精选中的卡片") {
        let current = cards.split(separator: ",").map(String.init)
        ForEach(
          current + SelectionMix.allCases.map(\.rawValue).filter { !current.contains($0) },
          id: \.self
        ) { name in
          HStack {
            Toggle(
              name,
              isOn: Binding(
                get: { current.contains(name) },
                set: { enabled in
                  let next = enabled ? current + [name] : current.filter { $0 != name }
                  if !next.isEmpty { cards = next.joined(separator: ",") }
                })
            ).toggleStyle(.checkbox)
            Spacer()
            if let i = current.firstIndex(of: name), i > 0 {
              Button("上移") {
                var next = current
                next.swapAt(i, i - 1)
                cards = next.joined(separator: ",")
              }
            }
          }
        }
      }
      Button("恢复默认布局") {
        sections = HomePart.initial
        cards = SelectionMix.initial
      }
    }
  }
}
struct PersonalRow: View {
  @Environment(Library.self) var lib
  @Environment(Player.self) var player
  @AppStorage("personalCards") private var cards = SelectionMix.initial
  @State private var suggestions = [SelectionMix: [Song]]()
  let part: HomePart
  var body: some View {
    if part == .listening, let song = player.current, !player.canSuggestQueue,
      !AppNetwork.shared.offline || lib.downloads.file(song) != nil
    {
      HStack(spacing: 16) {
        Button {
          lib.listening = true
        } label: {
          Cover(song.art, 10, seed: song.coverSeed).frame(width: 76, height: 76)
        }.buttonStyle(.plain)
        VStack(alignment: .leading, spacing: 4) {
          Text(
            player.playing || player.waiting || player.failure != nil
              ? player.playbackStatus : "继续收听"
          ).font(.callout).foregroundStyle(.secondary)
          Text(song.name).font(.title2.bold())
          Text(song.artist).foregroundStyle(.secondary)
        }.lineLimit(1)
        Spacer()
        if !song.live {
          ContinueTime()
        }
        PlayButton(diameter: 42, shortcut: "空格")
      }
    }
    if part == .personal, lib.hasMusic {
      let active = cards.split(separator: ",").compactMap { SelectionMix(rawValue: String($0)) }
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Text(part.rawValue).font(Design.sectionTitle)
          Spacer()
          if active.contains(.mood) {
            Menu("此刻心情 · " + lib.scene.name) {
              ForEach(Mix.scenes) { scene in Button(scene.name) { lib.scene = scene } }
            }.fixedSize().menuStyle(.borderlessButton).hoverHint("按场景、风格和本机收听偏好编排")
          }
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 16)], spacing: 12) {
          ForEach(active, id: \.self) { mix in
            let songs = suggestions[mix] ?? []
            if let first = songs.first {
              Button {
                lib.go(.selection(mix))
              } label: {
                HStack(spacing: 12) {
                  Cover(first.art, Design.coverRadius, seed: first.coverSeed).frame(
                    width: 56, height: 56)
                  VStack(alignment: .leading, spacing: 6) {
                    Text(mix == .mood ? "此刻 · " + lib.scene.name : mix.rawValue).fontWeight(
                      .semibold)
                    Text(songs.prefix(3).map(\.artist).joined(separator: " · ")).font(.callout)
                      .foregroundStyle(.secondary)
                  }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
              }.buttonStyle(ArtworkButton())
            }
          }
        }
        FrequentPlaylists()
        if AppNetwork.shared.offline && suggestions.values.allSatisfy(\.isEmpty) {
          Text("暂时没有可离线播放的精选曲目。").foregroundStyle(.secondary)
        }
      }.task(
        id: cards + lib.scene.id + String(lib.revision) + String(lib.downloads.records.count)
          + String(AppNetwork.shared.offline)
      ) {
        let result = await lib.recommend(active)
        if !Task.isCancelled { suggestions = result }
      }
    }
  }
}
private struct ContinueTime: View {
  @Environment(Player.self) var player
  var body: some View {
    Text(clock(player.progress.displaySecond) + " / " + clock(player.progress.duration))
      .monospacedDigit().foregroundStyle(.secondary)
  }
}
struct Welcome: View {
  @Environment(Library.self) var lib
  @Environment(\.dismiss) var dismiss
  @Environment(\.openSettings) var settings
  @AppStorage("settingsTab") var tab = SettingsTab.general
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("欢迎使用 Miyuvo").font(.largeTitle.bold())
      Text("从喜欢的音乐开始").foregroundStyle(.secondary)
      item("探索公开音乐", "headphones") {
        lib.browseSource = .audius
        lib.go(.discover)
      }
      item("添加本地音乐", "folder") { lib.chooseFiles() }
      item("导入资料库备份", "square.and.arrow.down") {
        tab = .library
        settings()
      }
      item("配置播放音源或迁移歌单", "waveform") { lib.showSources = true }
      DisclosureGroup("第一次使用，从哪里开始？") {
        VStack(alignment: .leading, spacing: 7) {
          Text("搜索平台决定在哪里查歌。浏览平台决定歌单广场和排行榜的内容，两者可以不同。")
          Text("播放音源负责提供音频。导入可信脚本后，选择并启用，在网络设置中测试取址，再双击歌曲试播。")
          Text("下载音质可单独选择，仅保存有权下载的歌曲。下载完成后，切换离线播放即可验证。")
        }.font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Text("本地音乐和公开曲目无需另配音源。单击选中，双击播放。").font(.callout).foregroundStyle(.secondary).fixedSize(
        horizontal: false, vertical: true)
      Button("跳过") { dismiss() }.buttonStyle(.plain).foregroundStyle(.secondary)
    }.padding(32).frame(width: 420)
  }
  func item(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
    Button {
      dismiss()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { action() }
    } label: {
      HStack {
        Label(title, systemImage: symbol)
        Spacer()
        Image(systemName: "chevron.right").foregroundStyle(.secondary)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}
