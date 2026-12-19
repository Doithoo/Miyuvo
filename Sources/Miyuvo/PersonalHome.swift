import SwiftUI

enum SelectionMix: String, CaseIterable {
  case frequent = "最近常听"
  case daily = "今日漫游"
  case rediscover = "久未听见"
}
extension CollectionData {
  func selected(_ mix: SelectionMix, downloads: [Song], day: Date = Date()) -> [Song] {
    let recentIDs = Set(recent.prefix(30).map(\.id))
    switch mix {
    case .frequent:
      return recent.filter { !$0.live }.sorted { plays($0) > plays($1) }
    case .rediscover:
      let last = Dictionary((listens ?? []).map { ($0.song.id, $0.date) }, uniquingKeysWith: max)
      let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: day) ?? day
      return likes.filter { song in
        !song.live && last[song.id].map { $0 < cutoff } == true
      }.sorted { (last[$0.id] ?? day) < (last[$1.id] ?? day) }
    case .daily:
      let eligible = tracks(in: Playlist(name: "", rule: SmartRule()), downloads: downloads).filter
      { !$0.live }
      let seed = Calendar.current.ordinality(of: .day, in: .era, for: day) ?? 0
      let liked = Set(likes.map(\.id))
      let artists = Set((recent.prefix(20) + likes.prefix(30)).map(\.artist))
      let ranked = eligible.map { song -> (Song, Int) in
        let value = song.id.utf8.reduce(seed) { ($0 &* 16_777_619) ^ Int($1) }
        var score = Int(((value &* 1_103_515_245) >> 12).magnitude % 100)
        if liked.contains(song.id) { score += 15 }
        if artists.contains(song.artist) { score += 25 }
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
      Button("恢复默认布局") { sections = HomePart.initial }
    }
  }
}
struct PersonalRow: View {
  @Environment(Library.self) var lib
  @Environment(Player.self) var player
  let part: HomePart
  var body: some View {
    if part == .listening, let song = player.current, !player.canSuggestQueue, !AppNetwork.shared.offline || lib.downloads.file(song) != nil {
      HStack(spacing: 16) {
        Button {
          lib.listening = true
        } label: {
          Cover(song.art, 10, seed: song.album).frame(width: 76, height: 76)
        }.buttonStyle(.plain)
        VStack(alignment: .leading, spacing: 4) {
          Text(player.playing ? "正在播放" : "继续收听").font(.callout).foregroundStyle(.secondary)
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
    if part == .personal, !lib.collectionSongs.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        Text(part.rawValue).font(.system(size: 17, weight: .semibold))
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 16)], spacing: 12) {
          ForEach(SelectionMix.allCases, id: \.self) { mix in
            let songs = lib.data.selected(mix, downloads: lib.downloads.saved).filter { !AppNetwork.shared.offline || lib.downloads.file($0) != nil }
            if let first = songs.first {
              Button {
                lib.go(.selection(mix))
              } label: {
                HStack(spacing: 12) {
                  Cover(first.art, 9, seed: mix.rawValue).frame(width: 56, height: 56)
                  VStack(alignment: .leading, spacing: 6) {
                    Text(mix.rawValue).fontWeight(.semibold)
                    Text(songs.prefix(3).map(\.artist).joined(separator: " · ")).font(.callout)
                      .foregroundStyle(.secondary)
                  }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
              }.buttonStyle(ArtworkButton())
            }
          }
        }
      }
    }
  }
}
private struct ContinueTime: View {
  @Environment(Player.self) var player
  var body: some View {
    Text(clock(player.progress.elapsed) + " / " + clock(player.progress.duration))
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
      Text("浏览平台提供歌曲信息。除公开音乐外，在线点播需要你有权使用的可信音源。").font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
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
