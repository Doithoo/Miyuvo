import SwiftUI

extension Library {
  var collectionSongs: [Song] {
    data.tracks(in: Playlist(name: "", rule: SmartRule()), downloads: downloads.saved).filter {
      !$0.live
    }
  }
  func editList(_ id: String, _ update: (inout Playlist) -> Void) {
    guard let i = data.lists.firstIndex(where: { $0.id == id }) else { return }
    update(&data.lists[i])
  }
  func relocate(_ song: Song, player: Player) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.audio]
    panel.prompt = "重新关联"
    guard song.local, panel.runModal() == .OK, let file = panel.url else { return }
    Task {
      guard var replacement = await LocalFiles.scan([file]).first,
        Player.matchesDuration(replacement.duration, expected: song.duration),
        !data.local.contains(where: { $0.id != song.id && $0.url == replacement.url })
      else {
        notice = "文件不可用、时长不符或已在资料库中。"
        return
      }
      replacement.id = song.id
      var updated = data
      func replace(_ items: [Song]) -> [Song] { items.map { $0.id == song.id ? replacement : $0 } }
      updated.local = replace(updated.local)
      updated.likes = replace(updated.likes)
      updated.recent = replace(updated.recent)
      if updated.last?.id == song.id { updated.last = replacement }
      for i in updated.lists.indices { updated.lists[i].songs = replace(updated.lists[i].songs) }
      if let moments = updated.moments {
        updated.moments = moments.map {
          var m = $0
          if m.song.id == song.id { m.song = replacement }
          return m
        }
      }
      if let listens = updated.listens {
        updated.listens = listens.map {
          var l = $0
          if l.song.id == song.id { l.song = replacement }
          return l
        }
      }
      data = updated
      player.queue = replace(player.queue)
    }
  }
  func changeArt(_ id: String) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image]
    guard panel.runModal() == .OK, let file = panel.url else { return }
    guard let bytes = try? Data(contentsOf: file), let path = LocalFiles.saveCover(bytes) else {
      notice = "无法读取这张图片。"
      return
    }
    editList(id) { $0.artwork = path }
  }
  var repeated: [Song] {
    let groups = Dictionary(grouping: collectionSongs, by: Recording.init)
    return groups.compactMap { key, items -> [Song]? in
      guard key != nil, items.count > 1 else { return nil }
      return items.filter { song in
        items.contains { $0.id != song.id && abs($0.duration - song.duration) <= 1 }
      }
    }.flatMap { $0 }.sorted { $0.name < $1.name }
  }
}
struct CollectionBrowser: View {
  let albums: Bool
  let width: CGFloat
  @Environment(Library.self) var lib
  @State private var query = ""
  @AppStorage("rememberScroll") private var rememberScroll = true

  init(albums: Bool, width: CGFloat, query: String = "") {
    self.albums = albums
    self.width = width
    _query = State(initialValue: query)
  }
  var body: some View {
    let catalog = lib.collectionSongs
    let playable =
      AppNetwork.shared.offline ? catalog.filter { lib.downloads.file($0) != nil } : catalog
    let groups = WorkKey.groups(playable, albums: albums)
    let keys = groups.keys.filter {
      !$0.title.isEmpty
        && (query.isEmpty || ($0.title + " " + $0.artist).localizedCaseInsensitiveContains(query))
    }.sorted(by: WorkKey.ordered)
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        HStack {
          Text(albums ? "专辑" : "艺人").font(Design.pageTitle)
          Text(String(keys.count)).foregroundStyle(.secondary)
          Spacer()
          SearchBox(role: .collection, text: $query, width: 180)
        }
        LazyVGrid(
          columns: [
            GridItem(
              .adaptive(minimum: 138, maximum: 192), spacing: Design.gridGap, alignment: .top)
          ],
          spacing: 24
        ) {
          ForEach(keys, id: \.self) { key in
            let songs = groups[key] ?? []
            Button {
              lib.go(.works(key.artist, key.album))
            } label: {
              WorkCover(key: key, songs: songs, albums: albums)
            }.buttonStyle(ArtworkButton())
          }
        }
      }.padding(.horizontal, Layout.inset(width)).padding(.top, Design.pageTop).padding(
        .bottom, Layout.endSpace
      ).background {
        WindowOffset(page: .directories(albums), ready: true, enabled: rememberScroll) {
          lib.windowQuery = query
        }
      }
    }.overlay {
      if keys.isEmpty {
        if catalog.isEmpty {
          MusicEmptyState(
            symbol: albums ? "square.stack" : "music.mic", title: albums ? "还没有专辑" : "还没有艺人",
            hint: "收藏、导入或下载音乐后，可在这里浏览。")
        } else if playable.isEmpty {
          MusicEmptyState.offline
        } else {
          MusicEmptyState(
            symbol: "magnifyingglass", title: "没有匹配的作品", hint: "", clear: { query = "" })
        }
      }
    }
  }
}
struct PlaylistCover: View {
  let list: Playlist
  var body: some View {
    let arts = list.songs.prefix(4).map(\.art)
    Group {
      if list.artwork == nil && arts.count == 4 {
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
          ForEach(0..<2, id: \.self) { r in
            GridRow {
              ForEach(0..<2, id: \.self) { c in
                Cover(arts[2 * r + c], 0, seed: list.songs[2 * r + c].coverSeed).frame(
                  width: 20, height: 20)
              }
            }
          }
        }
      } else {
        Cover(list.artwork ?? arts.first ?? "", 7, seed: list.name)
      }
    }.frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 7))
  }
}
struct FollowButton: View {
  let shelf: Shelf
  @Environment(Library.self) var lib
  @State private var pending = [Song]()
  @State private var busy = false
  @State private var selection = Set<String>()
  @State private var baseline = Set<String>()
  @State private var firstReview = false
  var body: some View {
    Button(busy ? "检查中…" : "检查更新") {
      busy = true
      Task {
        defer { busy = false }
        do {
          let result = try await Catalog.loadShelf(shelf)
          guard let list = lib.data.lists.first(where: { $0.id == shelf.id && $0.following != nil })
          else { return }
          firstReview = list.remoteIDs == nil
          baseline = Set(result.songs.map(\.id)).union(list.remoteIDs ?? [])
          pending = lib.missingFromSavedShelf(shelf, songs: result.songs)
          selection = firstReview ? [] : Set(pending.map(\.id))
          if pending.isEmpty {
            lib.editList(shelf.id) { $0.remoteIDs = baseline }
            lib.notice = result.songs.count == result.total ? "歌单已是最新。" : "平台只返回部分歌曲，请稍后重试。"
          }
        } catch { lib.notice = error.localizedDescription }
      }
    }.buttonStyle(ListActionStyle()).disabled(busy || AppNetwork.shared.offline)
      .sheet(isPresented: Binding(get: { !pending.isEmpty }, set: { if !$0 { pending = [] } })) {
        VStack(alignment: .leading, spacing: 14) {
          HStack {
            Text(firstReview ? "核对已有歌单" : "发现 \(pending.count) 首新歌").font(.title2.bold())
            Spacer()
            Button(selection.count == pending.count ? "取消全选" : "全选") {
              selection = selection.count == pending.count ? [] : Set(pending.map(\.id))
            }
          }
          Text(firstReview ? "旧歌单没有上次的更新记录，请勾选需要补入的歌曲。" : "已删除的旧曲不会自动恢复。确认后，未勾选的歌曲也将标为已查看。")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          List(pending) { song in
            Toggle(
              isOn: Binding(
                get: { selection.contains(song.id) },
                set: { on in
                  if on { selection.insert(song.id) } else { selection.remove(song.id) }
                })
            ) {
              HStack {
                Text(song.name)
                Spacer()
                Text(song.artist).foregroundStyle(.secondary)
              }.lineLimit(1)
            }
          }
          HStack {
            Spacer()
            Button("取消") { pending = [] }.keyboardShortcut(.cancelAction)
            Button(selection.isEmpty ? "全部标为已查看" : "追加 \(selection.count) 首") {
              let chosen = pending.filter { selection.contains($0.id) }
              lib.editList(shelf.id) { list in
                guard list.following != nil else { return }
                var ids = Set(list.songs.map(\.id))
                list.songs += chosen.filter { ids.insert($0.id).inserted }
                list.remoteIDs = baseline
              }
              pending = []
            }.keyboardShortcut(.defaultAction)
          }
        }.padding(22).frame(width: 480, height: 460)
      }
  }
}
