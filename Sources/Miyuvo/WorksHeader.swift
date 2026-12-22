import SwiftUI

struct WorkKey: Hashable {
  let artist, album: String
  var title: String { album.isEmpty ? artist : album }
  init(_ song: Song, albums: Bool = true) {
    artist = albums ? song.albumOwner : song.artist
    album = albums ? song.album : ""
  }
  static func groups(_ songs: [Song], albums: Bool) -> [WorkKey: [Song]] {
    let groups = Dictionary(grouping: songs) { WorkKey($0, albums: albums) }
    return albums ? groups.mapValues(Song.albumOrder) : groups
  }
  static func ordered(_ a: WorkKey, _ b: WorkKey) -> Bool {
    let order = a.title.localizedStandardCompare(b.title)
    return order == .orderedSame
      ? a.artist.localizedStandardCompare(b.artist) == .orderedAscending
      : order == .orderedAscending
  }
}

struct WorkCover: View {
  let key: WorkKey
  let songs: [Song]
  let albums: Bool
  var body: some View {
    CaptionedCover(
      art: songs.first { !$0.art.isEmpty }?.art ?? "", title: key.title,
      subtitle: (albums && !key.artist.isEmpty ? key.artist + " · " : "") + "\(songs.count) 首")
  }
}

extension Song {
  static func albumOrder(_ songs: [Song]) -> [Song] {
    songs.sorted {
      ($0.discNumber ?? 1, $0.trackNumber ?? Int.max) < (
        $1.discNumber ?? 1, $1.trackNumber ?? Int.max
      )
    }
  }
}
enum WorkFilter: String, CaseIterable {
  case library = "已收录"
  case favorites = "我喜欢"
  case related = "合作作品"
  case online = "在线"
}
struct WorkLink: View {
  @Environment(Library.self) var lib
  let song: Song
  let album: Bool
  @State private var hover = false
  var body: some View {
    let text = album ? song.album : song.artist
    if text.isEmpty || song.live {
      Text(text)
    } else {
      Button {
        lib.go(.works(album ? song.albumOwner : song.artist, album ? song.album : ""))
      } label: {
        Text(text).underline(hover)
      }
      .buttonStyle(.plain).onHover { hover = $0 }.hoverHint(
        "查看" + (album ? "专辑" : "艺人") + " · " + text)
    }
  }
}
struct WorksHeader: View {
  let artist, album: String
  let tracks: [Song]
  @Binding var filter: WorkFilter
  @Binding var online: [Song]
  @State private var loading = false
  @State private var error = ""
  @State private var request = 0
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack {
        if let year = tracks.compactMap(\.releaseYear).first, !album.isEmpty {
          Text(String(year) + " 年").foregroundStyle(.secondary)
        }
        Picker("作品范围", selection: $filter) {
          Text("已收录").tag(WorkFilter.library)
          if album.isEmpty {
            Text("我喜欢").tag(WorkFilter.favorites)
            Text("合作作品").tag(WorkFilter.related)
          }
          if !AppNetwork.shared.offline {
            Text(album.isEmpty ? "热门作品 · 网易云" : "在线专辑 · 网易云").tag(WorkFilter.online)
          }
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
        if loading { ProgressView().controlSize(.small) }
      }
      if !error.isEmpty && filter == .online {
        HStack {
          Text(error).foregroundStyle(.secondary)
          Button("重试") { request += 1 }
        }
      }
    }.padding(.bottom, 12)
      .onChange(of: AppNetwork.shared.offline) {
        if AppNetwork.shared.offline { filter = .library }
      }
      .task(id: filter.rawValue + String(request)) {
        loading = false
        guard filter == .online, !AppNetwork.shared.offline else { return }
        loading = true
        error = ""
        defer { if !Task.isCancelled { loading = false } }
        do {
          let results = try await OnlineScope.search(
            album.isEmpty ? artist : album, album.isEmpty ? .artist : .album)
          try Task.checkCancellation()
          guard
            let match = results.entities.first(where: { result in
              Recording.key(result.title) == Recording.key(album.isEmpty ? artist : album)
                && (album.isEmpty || Recording.key(result.subtitle) == Recording.key(artist))
            })
          else { throw Problem("未找到名称匹配的作品。") }
          let songs = try await match.songs()
          try Task.checkCancellation()
          online = album.isEmpty ? songs : Song.albumOrder(songs)
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
      }
  }
}
struct AvailabilityAction: View {
  let songs: [Song]
  @Environment(Library.self) var lib
  @State private var presented = false
  var body: some View {
    if !AppNetwork.shared.offline, lib.active != nil, songs.contains(where: \.needsSource) {
      Button("检查音源…") { presented = true }
        .sheet(isPresented: $presented) { AvailabilitySheet(songs: songs.filter(\.needsSource)) }
    }
  }
}
private struct AvailabilitySheet: View {
  let songs: [Song]
  @Environment(Library.self) var lib
  @Environment(\.dismiss) var dismiss
  @State private var results = [String: String]()
  @State private var task: Task<Void, Never>?
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("检查在线可用性").font(.title2.bold())
      Text("将向「\(lib.active?.name ?? "")」发送 \(songs.count) 首曲目信息，逐首取址并试读音频头。结果仅反映当前连接，不播放或移除歌曲。")
        .foregroundStyle(.secondary)
      List(songs) { song in
        HStack {
          Text(song.name).lineLimit(1)
          Spacer()
          Text(results[song.id] ?? "待检查").foregroundStyle(.secondary)
        }
      }
      HStack {
        Text("\(results.count) / \(songs.count)").monospacedDigit()
        Spacer()
        if task != nil {
          Button("停止") {
            task?.cancel()
            task = nil
          }
        } else {
          Button("开始检查") { run() }.disabled(lib.active == nil || AppNetwork.shared.offline)
        }
        Button("关闭") { dismiss() }
      }
    }.padding(22).frame(width: 490, height: 410).onDisappear { task?.cancel() }
  }
  func run() {
    guard let source = lib.active else { return }
    results = [:]
    task = Task {
      defer { if !Task.isCancelled { task = nil } }
      for song in songs {
        guard !Task.isCancelled, lib.allows(source, primary: source) else { return }
        do {
          let stream = try await Resolution(
            source: source, song: song, quality: lib.quality, matchCatalogs: false
          ).stream()
          guard !Task.isCancelled, lib.allows(source, primary: source) else { return }
          var request = URLRequest(url: stream.url, timeoutInterval: 12)
          request.setValue("bytes=0-63", forHTTPHeaderField: "Range")
          let (bytes, response) = try await AppNetwork.shared.session.bytes(for: request)
          defer { bytes.task.cancel() }
          var it = bytes.makeAsyncIterator()
          let first = try await it.next()
          try Task.checkCancellation()
          let code = (response as? HTTPURLResponse)?.statusCode ?? 0
          results[song.id] =
            [200, 206].contains(code) && first != nil
              && response.mimeType?.hasPrefix("text/") != true ? "可访问" : "音频未确认"
        } catch { if !Task.isCancelled { results[song.id] = "暂不可用" } }
      }
    }
  }
}
