import SwiftUI

struct Content: View {
  @Environment(\.activeAccent) private var accent
  @Environment(Library.self) private var lib
  @Environment(Player.self) private var player
  let page: Page
  let paneWidth: CGFloat
  private var inset: CGFloat { Layout.inset(paneWidth) }
  private var grid: Bool { page == .local && showAlbums && selectedAlbum == nil }
  private var sortable: Bool { page != .queue && page != .radio && !grid }
  @AppStorage("trackAlbums") private var showAlbum = true
  @AppStorage("trackPlays") private var showPlays = true
  @AppStorage("trackCovers") private var showCovers = true
  private var columns: TrackColumns? {
    sortable
      ? TrackColumns(
        width: paneWidth - 2 * inset, album: showAlbum, plays: showPlays, cover: showCovers) : nil
  }
  let filterFocus: FocusState<Bool>.Binding
  @State private var onlineScope = LocalScope.song
  @State private var workFilter = WorkFilter.library
  @State private var onlineWorks = [Song]()
  @State private var entity: SearchEntity?
  @State private var entities = [SearchEntity]()
  @AppStorage("preferredPlatform") private var preferredPlatform = ""
  @State private var localScope = LocalScope.all
  @State private var hits = SearchHits()
  @State private var retryMissing = false
  @State private var fetched = [Song]()
  @State private var shelfTotal = 0
  @State private var loading = true
  @State private var error: String?
  @State private var retry = 0
  @AppStorage("showAlbums") private var showAlbums = false
  @State private var selectedAlbum: String?
  @State private var anchor: Int?
  @AppStorage("rememberScroll") private var rememberScroll = true
  @State private var filter = ""
  @State private var confirmingClear = false
  @State private var scope = TrackFilter.all
  @State private var order = TrackOrder()
  @State private var restoring: ListPosition?
  @State private var trackPage = 0
  @State private var jumpToTop = false
  private var paginated: Bool {
    switch page {
    case .works, .duplicates, .shelf, .mix, .list, .likes, .search, .recent, .downloads, .missing:
      return true
    case .local: return !grid
    default: return false
    }
  }
  @State private var localSizes = [URL: Int64]()
  @State private var locateCurrent = false

  @State private var highlighted: TrackSelection?
  @FocusState private var rowsFocused: Bool
  @State private var editing = false
  @State private var selected = Set<String>()
  @State private var dropID: String?
  @State private var dragPrefix = UUID().uuidString
  private var playlist: Playlist? {
    guard case .list(let id) = page else { return nil }
    return lib.data.lists.first { $0.id == id }
  }
  var pageTitle: String? {
    if case .shelf = page { return nil }
    if case .list(let id) = page { return lib.data.lists.first { $0.id == id }?.name ?? page.title }
    return page.title
  }
  private var emptyLibrary: (symbol: String, title: String, hint: String)? {
    switch page {
    case .downloads
    where lib.downloads.records.isEmpty && lib.downloads.jobs.isEmpty && lib.downloads.issue == nil:
      return ("arrow.down.circle", "还没有已下载的音乐", "在歌曲菜单中选择「下载到本机」，离线时也能收听。")
    case .local where lib.data.local.isEmpty:
      return ("music.note.house", "还没有本地音乐", "将音频文件或文件夹拖到这里，或按 ⌘O 导入。")
    case .likes where lib.data.likes.isEmpty:
      return ("heart", "还没有喜欢的歌曲", "点歌曲旁的爱心，把喜欢的音乐留在这里。")
    case .recent where lib.data.recent.isEmpty:
      return ("clock", "还没有播放记录", "听过的歌曲和电台会出现在这里。")
    default: return nil
    }
  }
  var songs: [Song] {
    switch page {
    case .selection: return fetched
    case .works(let artist, let album):
      if workFilter == .online && !AppNetwork.shared.offline { return onlineWorks }
      let rows = lib.collectionSongs.filter { song in
        if !album.isEmpty { return song.albumOwner == artist && song.album == album }
        if workFilter == .related {
          return song.artist != artist
            && song.artist.components(separatedBy: CharacterSet(charactersIn: "、,&，/")).contains {
              $0.trimmingCharacters(in: .whitespaces) == artist
            }
        }
        return song.artist == artist && (workFilter != .favorites || lib.liked(song))
      }
      return album.isEmpty
        ? rows.sorted { lib.data.plays($0) > lib.data.plays($1) } : Song.albumOrder(rows)
    case .duplicates: return lib.repeated
    case .missing:
      return lib.data.local.filter {
        FileManager.default.fileExists(atPath: $0.url?.path ?? "") == false
      } + lib.downloads.records.filter { !$0.available }.map(\.song)
    case .downloads: return lib.downloads.saved
    case .likes: return lib.data.likes
    case .recent: return lib.data.recent
    case .local:
      guard showAlbums, let selectedAlbum else { return lib.data.local }
      return lib.data.local.filter { $0.album == selectedAlbum }
    case .list:
      return playlist.map { lib.data.tracks(in: $0, downloads: lib.downloads.saved) } ?? []
    case .radio: return Catalog.stations
    case .queue: return player.queue
    case .search(_, .library): return fetched
    default: return fetched
    }
  }
  func fetch() async {
    loading = true
    error = nil
    defer { if !Task.isCancelled { loading = false } }
    do {
      if case .search(let term, let provider) = page, provider == .all || provider == .wy,
        onlineScope != .song
      {
        if let entity {
          let songs = try await entity.songs()
          try Task.checkCancellation()
          fetched = songs
        } else {
          let results = try await OnlineScope.search(LocalMatch.expanded(term), onlineScope)
          try Task.checkCancellation()
          entities = results.entities
          fetched = results.songs
        }
        return
      }
      switch page {
      case .shelf(let item):
        if retry == 0, let available = lib.discovery.fullCharts[item.id], !available.isEmpty {
          fetched = available
          shelfTotal = max(item.count, available.count)
        } else {
          let result = try await Catalog.loadShelf(item)
          try Task.checkCancellation()
          fetched = result.songs
          shelfTotal = result.total
          if fetched.count == shelfTotal { lib.discovery.updatePreview(item, songs: fetched) }
        }
      case .selection(let mix): fetched = await lib.recommend([mix])[mix] ?? []
      case .mix(let mix): fetched = try await Catalog.audius(mix: mix)
      case .search(let term, .library):
        let data = lib.data
        let downloads = lib.downloads.saved
        let mode = localScope
        let files = lib.downloads.records.map(\.file)
        let task = Task.detached(priority: .userInitiated) {
          mode.results(term, collection: data, downloads: downloads, files: files)
        }
        let rows = await withTaskCancellationHandler(
          operation: { await task.value }, onCancel: { task.cancel() })
        if !Task.isCancelled { fetched = rows }
      case .search(let term, .all):
        if retryMissing {
          hits.pending = hits.failed
          hits.failed = []
          retryMissing = false
        } else {
          hits = SearchHits()
        }
        hits.choices =
          UserDefaults.standard.dictionary(forKey: "sourceChoices") as? [String: String] ?? [:]
        let preferred = Set(
          lib.data.likes.map(\.id) + lib.downloads.saved.map(\.id) + lib.data.local.map(\.id))
        hits.history = Set(lib.data.recent.map(\.id))
        hits.preferredPlatform = Provider(rawValue: preferredPlatform)
        let searchTerm = LocalMatch.expanded(term)
        if hits.raw.isEmpty {
          let local = lib.data.local
          let matches = await Task.detached { local.filter { LocalMatch.matches($0, term: term) } }
            .value
          try Task.checkCancellation()
          hits.raw = matches
        }
        await withTaskGroup(of: (Provider, [Song]?).self) { group in
          for provider in Provider.online where hits.pending.contains(provider) {
            group.addTask { (provider, try? await Catalog.search(searchTerm, in: provider)) }
          }
          for await (provider, results) in group {
            guard !Task.isCancelled else { return }
            hits.pending.remove(provider)
            if let results { hits.raw += results } else { hits.failed.insert(provider) }
            hits.rebuild(
              query: term, preferred: preferred,
              preserve: highlighted != nil || anchor.map { $0 > 0 } == true || trackPage > 0)
            fetched = hits.songs
          }
        }
        if hits.failed.count == Provider.online.count { throw Problem("暂时无法连接在线曲库，请稍后重试。") }
      case .search(let term, let provider): fetched = try await Catalog.search(term, in: provider)
      default: break
      }
    } catch {
      if !Task.isCancelled {
        self.error = error.localizedDescription
        if !fetched.isEmpty { lib.notice = "刷新失败，已保留上次载入的曲目。" }
      }
    }
  }
  var body: some View {
    ScrollViewReader { proxy in
      content
        .onChange(of: locateCurrent) { _, _ in
          withAnimation { proxy.scrollTo(player.index, anchor: .center) }
        }
        .onChange(of: jumpToTop) { proxy.scrollTo("trackListTop", anchor: .top) }
    }
  }
  private var content: some View {
    let term = filter.trimmingCharacters(in: .whitespacesAndNewlines)
    let original =
      AppNetwork.shared.offline && page != .queue && page != .missing && page != .downloads
      ? songs.filter { lib.downloads.file($0) != nil } : songs
    let tracks =
      sortable
      ? order.rows(
        original, term: term, filter: scope, data: lib.data,
        downloaded: scope == .downloaded
          ? Set(lib.downloads.records.filter(\.available).map(\.id)) : []) : original
    let layout = columns
    let pages = TrackPages(count: tracks.count, requested: trackPage, enabled: paginated)
    let compactHeader = playlist != nil || page == .likes || page == .recent
    let list = ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        if let pageTitle {
          HStack {
            if let playlist, paneWidth >= 745 { PlaylistCover(list: playlist) }
            if case .works = page, let first = original.first {
              Cover(first.art, 10, seed: pageTitle).frame(width: 80, height: 80)
            }
            VStack(alignment: .leading, spacing: 4) {
              Text(pageTitle).font(Design.pageTitle).lineLimit(1).hoverHint(
                pageTitle)
              if sortable && !original.isEmpty {
                HStack(spacing: 12) {
                  let details = summary(tracks, total: original.count)
                  ViewThatFits(in: .horizontal) {
                    Text(details).fixedSize()
                    if tracks.count != original.count {
                      Text("\(tracks.count) / \(original.count) 首").fixedSize().hoverHint(details)
                    }
                    Text("\(tracks.count) 首").hoverHint(details)
                  }.font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit().lineLimit(
                    1)
                  if pages.total > 1 { TrackPager(pages: pages, select: turnPage) }
                }
              }
            }
            Spacer()
            if compactHeader && !editing && emptyLibrary == nil {
              trackActions(tracks, original: original)
            }
            if page == .downloads {
              Button("打开文件夹") { lib.downloads.openFolder() }.buttonStyle(ListActionStyle())
            }
          }.padding(.bottom, compactHeader && !editing ? 12 : 16)
          if editing, let list = playlist {
            BatchBar(list: list, tracks: tracks, ids: $selected) {
              selected = []
              editing = false
            }
          }
        }
        if case .works(let artist, let album) = page {
          WorksHeader(
            artist: artist, album: album, tracks: original, filter: $workFilter,
            online: $onlineWorks
          )
          .onChange(of: workFilter) {
            trackPage = 0
            highlighted = nil
            selected = []
            order = TrackOrder()
          }
          if album.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
              HStack {
                ForEach(Set(original.map(\.album)).filter { !$0.isEmpty }.sorted(), id: \.self) {
                  title in
                  Button(title) {
                    lib.go(
                      .works(original.first { $0.album == title }?.albumOwner ?? artist, title))
                  }.buttonStyle(ListActionStyle())
                }
              }
            }.padding(.bottom, 12)
          } else {
            Button(artist) { lib.go(.works(artist, "")) }.buttonStyle(.plain).foregroundStyle(
              .secondary
            ).padding(.bottom, 12)
          }
        }
        if let shelf = playlist?.following { FollowButton(shelf: shelf).padding(.bottom, 10) }
        if selected.count > 1 && !editing {
          let batch = tracks.filter { selected.contains($0.id) }
          HStack {
            Text("已选 " + String(batch.count) + " 首").foregroundStyle(.secondary)
            Button("下一首播放") { for song in batch { player.enqueue(song) } }
            Button("加入队尾") { player.append(batch) }
            Button("下载") { lib.downloads.ask(batch, group: playlist?.name) }
            Button("新建歌单") { lib.beginPlaylist(batch) }
            AvailabilityAction(songs: batch)
            Spacer()
            Button("取消") {
              selected = []
              highlighted = nil
            }
          }.buttonStyle(ListActionStyle()).padding(.bottom, 10)
        }
        if page == .downloads { DownloadQueueView(store: lib.downloads) }
        if emptyLibrary == nil && !editing && (page != .downloads || !original.isEmpty) {
          if !compactHeader { listHeader(tracks, original: original, pages: pages) }
          if let layout, !tracks.isEmpty {
            TrackColumnHeader(columns: layout, order: orderBinding)
          }
        }
        if !entities.isEmpty && entity == nil && !loading && error == nil {
          EntityGrid(items: entities) { item in
            if item.scope == .list {
              lib.go(.shelf(item.shelf))
            } else {
              entity = item
              retry += 1
            }
          }
        } else if grid && !tracks.isEmpty {
          Albums(songs: tracks, selection: $selectedAlbum)
        } else if !tracks.isEmpty {
          LazyVStack(spacing: 0) {
            ForEach(pages.visible, id: \.self) { i in
              if let list = playlist, editing {
                editable(tracks[i], i, list)
              } else {
                if case .works(_, let album) = page, !album.isEmpty, order.field == .original,
                  let disc = tracks[i].discNumber,
                  i == pages.visible.lowerBound || tracks[i - 1].discNumber != disc
                {
                  Text("DISC " + String(disc)).font(.caption.bold()).foregroundStyle(.secondary)
                    .padding(.vertical, 8)
                }
                SongRow(
                  page: page, song: tracks[i], position: i,
                  columns: layout, variants: hits.sources[tracks[i].id] ?? [],
                  choose: { song in
                    guard case .search(let term, .all) = page else { return }
                    for item in hits.sources[tracks[i].id] ?? [] { hits.choices[item.id] = song.id }
                    UserDefaults.standard.set(hits.choices, forKey: "sourceChoices")
                    hits.rebuild(query: term, preferred: [], preserve: true)
                    fetched = hits.songs
                    highlighted = TrackSelection(id: song.id, position: i)
                  }, multi: selected.contains(tracks[i].id),
                  pick: {
                    rowsFocused = true
                    let flags = NSEvent.modifierFlags
                    if page != .queue && flags.contains(.shift), let j = highlighted?.position,
                      tracks.indices.contains(j)
                    {
                      selected = Set(tracks[min(i, j)...max(i, j)].map(\.id))
                    } else if page != .queue && flags.contains(.command) {
                      if selected.isEmpty, let h = highlighted { selected.insert(h.id) }
                      if !selected.insert(tracks[i].id).inserted {
                        selected.remove(tracks[i].id)
                        highlighted = nil
                        return
                      }
                    } else {
                      selected = []
                    }
                    highlighted = TrackSelection(id: tracks[i].id, position: i)
                  }, highlighted: $highlighted
                ) {
                  if page == .queue {
                    player.select(i)
                  } else if page == .downloads {
                    let playable = tracks.filter { lib.downloads.file($0) != nil }
                    if let index = playable.firstIndex(where: { $0.id == tracks[i].id }) {
                      player.play(playable, at: index)
                    } else {
                      lib.notice = "下载文件已移动或删除。请从歌曲菜单重新下载。"
                    }
                  } else {
                    player.play(tracks, at: i, playlistID: playlist?.id)
                  }
                }.draggable(
                  lib.drag(
                    selected.contains(tracks[i].id)
                      ? tracks.filter { selected.contains($0.id) } : [tracks[i]])
                ) { Text(tracks[i].name).padding(8).background(.regularMaterial, in: Capsule()) }
              }
            }
          }.scrollTargetLayout()
            .focusable().focusEffectDisabled().focused($rowsFocused)
            .onKeyPress(keys: [.upArrow, .downArrow, .return]) { key in
              guard !tracks.isEmpty, !editing, !lib.listening else { return .ignored }
              let i = highlighted.flatMap {
                tracks.indices.contains($0.position) && tracks[$0.position].id == $0.id
                  ? $0.position : nil
              }
              if key.key == .return {
                guard let i else { return .ignored }
                if page == .queue {
                  player.select(i)
                } else {
                  player.play(tracks, at: i, playlistID: playlist?.id)
                }
              } else {
                let j =
                  i.map { min(tracks.count - 1, max(0, $0 + (key.key == .upArrow ? -1 : 1))) }
                  ?? pages.visible.lowerBound
                if paginated { trackPage = TrackPages.page(containing: j) }
                selected = []
                highlighted = TrackSelection(id: tracks[j].id, position: j)
                anchor = j
              }
              return .handled
            }
          if pages.total > 1 {
            TrackPager(pages: pages, select: turnPage)
              .frame(maxWidth: .infinity).padding(.top, 16)
          }
        } else if loading || lib.importing {
          ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(45)
        } else if let error {
          VStack(spacing: 12) {
            Text(error).foregroundStyle(.secondary)
            Button("重试") { retry += 1 }
          }.frame(maxWidth: .infinity).padding(.vertical, 30)
        } else if sortable && (!term.isEmpty || scope != .all) && emptyLibrary == nil {
          VStack(spacing: 12) {
            Text("没有匹配的歌曲").foregroundStyle(.secondary)
            Button("清除筛选") {
              filter = ""
              scope = .all
            }.buttonStyle(ListActionStyle())
          }.padding(.vertical, 48).frame(maxWidth: .infinity)
        } else if emptyLibrary == nil && page != .downloads {
          empty
        }
      }.padding(.horizontal, inset).padding(.top, Design.pageTop).padding(.bottom, Layout.endSpace)
        .frame(
          maxWidth: .infinity, alignment: .leading
        ).id("trackListTop")
    }
    let scrolled = list.scrollPosition(id: $anchor, anchor: .top)
      .onChange(of: lib.sortChange?.token) {
        restoreSort()
      }
      .onChange(of: selected) {
        if lib.page == page { lib.selectedSongs = tracks.filter { selected.contains($0.id) } }
      }
      .onChange(of: highlighted?.id) {
        if lib.page == page && selected.isEmpty {
          lib.selectedSongs = tracks.filter { $0.id == highlighted?.id }
        }
      }
    let positioned = scrolled.onAppear {
      if paginated, rememberScroll, let previous = lib.lastPosition(page) {
        filter = previous.filter
        scope = previous.scope
        order = previous.order
        restoring = previous
      }
    }.onChange(of: restoring != nil && !loading) {
      if let restoring { restoreAnchor(restoring, in: tracks) }
    }
    .onChange(of: pages.total) {
      if !loading && restoring == nil && trackPage >= pages.total { turnPage(pages.total - 1) }
    }
    .onChange(of: lib.page) {
      if (page == .likes || page == .recent) && lib.page != page {
        rowsFocused = false
        highlighted = nil
        selected = []
      }
    }
    .onDisappear {
      if lib.page == page { lib.selectedSongs = [] }
      if paginated, restoring == nil {
        lib.storePosition(
          rememberScroll
            ? ListPosition(
              id: anchor.flatMap { pages.visible.contains($0) ? tracks[$0].id : nil },
              filter: filter, scope: scope, order: order, pageIndex: pages.index) : nil, on: page)
      }
    }
    return positioned.overlay {
      if let emptyLibrary, !lib.importing, !loading, error == nil {
        VStack(spacing: 10) {
          Image(systemName: emptyLibrary.symbol).font(.system(size: 42, weight: .light))
            .foregroundStyle(.tertiary).padding(.bottom, 4)
          Text(emptyLibrary.title).font(.system(size: 17, weight: .semibold))
          Text(emptyLibrary.hint)
            .foregroundStyle(.secondary)
        }.padding(.bottom, Layout.indicatorBottom).allowsHitTesting(false)
      }
    }.onChange(of: filter) {
      highlighted = nil
      selected = []
    }
    .onChange(of: scope) {
      highlighted = nil
      selected = []
    }
    .onChange(of: selectedAlbum) {
      highlighted = nil
      filter = ""
      scope = .all
    }
    .onChange(of: showAlbums) {
      highlighted = nil
      filter = ""
      scope = .all
      selectedAlbum = nil
    }
    #if DEBUG
      .onAppear {
        if ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] != nil,
          ProcessInfo.processInfo.environment["MIYUVO_PAGE"] == "playlist"
        {
          editing = true
          selected = ["mist", "pool"]
        } else if ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] != nil,
          ProcessInfo.processInfo.environment["MIYUVO_PAGE"] == "tracks"
        {
          if ProcessInfo.processInfo.environment["MIYUVO_SORT_PREVIEW"] == "1" {
            order.choose(.plays)
          } else {
            highlighted = TrackSelection(id: "jazz", position: 1)
          }
        }
      }
    #endif
    .task(id: page == .local ? lib.data.local.compactMap(\.url) : []) {
      guard page == .local else { return }
      let sizes = await TrackOrder.localSizes(lib.data.local.compactMap(\.url))
      if !Task.isCancelled { localSizes = sizes }
    }
    .task(id: retry) { await fetch() }
    .onChange(of: AppNetwork.shared.route) { _, _ in retry += 1 }
  }

  private func turnPage(_ index: Int) {
    guard index != trackPage else { return }
    restoring = nil
    highlighted = nil
    anchor = nil
    trackPage = index
    jumpToTop.toggle()
  }

  // Only user edits reset the page. Restoring saved filters must keep the saved position.
  private func restoreSort() {
    if let change = lib.sortChange, change.page == page {
      order = change.value
      turnPage(0)
    }
  }
  private var orderBinding: Binding<TrackOrder> {
    Binding(
      get: { order },
      set: { next in
        lib.sort(page, from: order, to: next)
        order = next
        turnPage(0)
      })
  }
  private func restarting<Value: Equatable>(_ value: Binding<Value>) -> Binding<Value> {
    Binding(
      get: { value.wrappedValue },
      set: {
        guard value.wrappedValue != $0 else { return }
        value.wrappedValue = $0
        turnPage(0)
      })
  }

  private func restoreAnchor(_ restoring: ListPosition, in rows: [Song]) {
    let row = restoring.id.flatMap { id in rows.firstIndex { $0.id == id } }
    let requested = row.map(TrackPages.page(containing:)) ?? restoring.pageIndex
    trackPage = TrackPages(count: rows.count, requested: requested).index
    anchor = row
    self.restoring = nil
  }
  private func summary(_ rows: [Song], total: Int) -> String {
    var bytes: Int64?
    if page == .downloads {
      let ids = Set(rows.map(\.id))
      bytes = lib.downloads.records.lazy.filter { ids.contains($0.id) }.reduce(Int64(0)) {
        $0 + $1.bytes
      }
    }
    if page == .local && !localSizes.isEmpty {
      let sizes = rows.compactMap { $0.url.flatMap { localSizes[$0] } }
      if sizes.count == rows.count { bytes = sizes.reduce(0, +) }
    }
    let prefix = scope == .all ? "" : scope.rawValue + "  ·  "
    return prefix + TrackOrder.summary(rows, total: total, bytes: bytes)
  }

  @ViewBuilder private func editable(_ song: Song, _ index: Int, _ list: Playlist) -> some View {
    let movable = list.rule == nil && filter.isEmpty && scope == .all && order.field == .original
    let checked = selected.contains(song.id)
    let row = HStack(spacing: 12) {
      Button {
        if checked { selected.remove(song.id) } else { selected.insert(song.id) }
      } label: {
        HStack(spacing: 13) {
          Image(systemName: checked ? "checkmark.circle.fill" : "circle").font(.title3)
            .foregroundStyle(checked ? accent : Color.secondary).frame(width: 24)
          Cover(song.art, 6, seed: song.coverSeed).frame(
            width: 42, height: 42)
          VStack(alignment: .leading, spacing: 3) {
            Text(song.name).font(.system(size: 14, weight: .medium))
            WorkLink(song: song, album: false).font(Design.detail).foregroundStyle(.secondary)
          }.frame(maxWidth: .infinity, alignment: .leading)
          WorkLink(song: song, album: true).foregroundStyle(.secondary).frame(
            width: 146, alignment: .leading)
          Text(song.live ? "直播" : clock(song.duration)).monospacedDigit().foregroundStyle(
            .secondary)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).hoverHint((checked ? "取消选择 " : "选择 ") + song.name)
      if movable {
        Image(systemName: "line.3.horizontal").frame(width: 28, height: 38).foregroundStyle(
          .secondary
        )
        .contentShape(Rectangle()).draggable(dragPrefix + song.id) {
          Text(song.name).padding(9).background(.regularMaterial, in: Capsule())
        }
        .hoverHint("拖动排序，已选歌曲一起移动")
      }
    }.lineLimit(1).padding(.horizontal, 7).frame(height: 56)
      .background(
        dropID == song.id ? accent.opacity(0.17) : Color.primary.opacity(checked ? 0.045 : 0),
        in: RoundedRectangle(cornerRadius: 8))
    if movable {
      row.dropDestination(for: String.self) { items, point in
        guard let item = items.first, item.hasPrefix(dragPrefix) else { return false }
        let source = String(item.dropFirst(dragPrefix.count))
        let ids: Set<String> = selected.contains(source) ? selected : [source]
        withAnimation { lib.data.move(ids, in: list.id, to: song.id, after: point.y > 28) }
        return true
      } isTargeted: {
        if $0 { dropID = song.id } else if dropID == song.id { dropID = nil }
      }
    } else {
      row
    }
  }
  @ViewBuilder func listHeader(_ tracks: [Song], original: [Song], pages: TrackPages) -> some View {
    if case .search(let term, let selected) = page {
      HStack(spacing: 6) {
        if !AppNetwork.shared.offline {
          SearchScopes(selection: selected) { provider in
            lib.provider = provider
            lib.go(.search(term, provider))
          }.frame(width: 416)
        } else {
          Text("我的音乐").fontWeight(.semibold)
        }
        Spacer()
        if selected == .all && onlineScope == .song && !hits.pending.isEmpty {
          ProgressView().controlSize(.small)
        }
        if selected == .all && onlineScope == .song && !hits.failed.isEmpty {
          Button {
            retryMissing = true
            retry += 1
          } label: {
            Image(systemName: "arrow.clockwise")
          }
          .buttonStyle(.plain).disabled(loading).hoverHint(
            "重试未响应平台 · " + hits.failed.map(\.rawValue).sorted().joined(separator: "、"))
        }
        Text("“\(term)”").foregroundStyle(.secondary).lineLimit(1)
      }.padding(.bottom, 14)
      if selected == .all || selected == .wy {
        HStack {
          Picker("查找范围", selection: $onlineScope) {
            ForEach(LocalScope.allCases.filter { $0 != .all }, id: \.self) {
              Text($0.rawValue).tag($0)
            }
          }.labelsHidden().pickerStyle(.segmented).fixedSize()
            .onChange(of: onlineScope) {
              entity = nil
              entities = []
              fetched = []
              retryMissing = false
              trackPage = 0
              highlighted = nil
              self.selected = []
              retry += 1
            }
          Spacer()
          if onlineScope != .song {
            Text("网易云").font(.caption).foregroundStyle(.secondary)
          } else if selected == .all {
            Menu(preferredPlatform.isEmpty ? "自动择源" : "优先 " + preferredPlatform) {
              Button("自动择源") { preferredPlatform = "" }
              ForEach(Provider.online) { p in Button(p.rawValue) { preferredPlatform = p.rawValue }
              }
            }.menuStyle(.borderlessButton).fixedSize().hoverHint("同一录音优先平台，单曲指定版本优先")
              .onChange(of: preferredPlatform) { retry += 1 }
          }
        }.padding(.bottom, 12)
        if let entity {
          Button {
            self.entity = nil
            fetched = []
            trackPage = 0
            highlighted = nil
            self.selected = []
          } label: {
            Label(
              entity.title + (entity.scope == .artist ? " · 热门作品" : " · 专辑曲目"),
              systemImage: "chevron.left")
          }.buttonStyle(.plain).font(.headline).padding(.bottom, 14).disabled(loading)
        }
      }
      if selected == .library {
        Picker("查找范围", selection: $localScope) {
          ForEach(LocalScope.allCases, id: \.self) { scope in Text(scope.rawValue).tag(scope) }
        }.labelsHidden().pickerStyle(.segmented).fixedSize().padding(.bottom, 12)
          .onChange(of: localScope) {
            trackPage = 0
            highlighted = nil
            self.selected = []
            retry += 1
          }
      }
    }
    if case .shelf(let item) = page {
      VStack(alignment: .leading, spacing: 15) {
        HStack(spacing: 21) {
          Cover(item.art, 15, seed: item.title).frame(width: 145, height: 145).shadow(
            color: .black.opacity(0.1), radius: 6, y: 4)
          VStack(alignment: .leading, spacing: 9) {
            Text(item.title).font(Design.pageTitle).lineLimit(2)
            Text(
              item.source.rawValue
                + (item.subtitle == item.source.rawValue ? "" : "  ·  " + item.subtitle)
            )
            .lineLimit(1).foregroundStyle(.secondary)
            if !fetched.isEmpty {
              HStack(spacing: 10) {
                playAll(tracks)
                let saved = lib.data.lists.contains { $0.id == item.id }
                Button {
                  lib.saveShelf(item, songs: fetched)
                } label: {
                  Label(saved ? "查看收藏" : "收藏歌单", systemImage: saved ? "checkmark" : "plus")
                }.buttonStyle(ListActionStyle()).hoverHint(saved ? "查看已收藏的歌单" : "将当前歌单保存到我的歌单")
                Menu {
                  Button("加入队尾") { player.append(tracks) }
                  Button("下载…") { lib.downloads.ask(tracks, group: item.title) }
                  if saved {
                    let count = lib.missingFromSavedShelf(item, songs: fetched).count
                    if count > 0 {
                      Button("补入收藏中缺少的 \(count) 首") {
                        lib.completeSavedShelf(item, songs: fetched)
                      }
                    }
                  }
                  Button("关注更新…") {
                    lib.saveShelf(item, songs: fetched)
                    lib.editList(item.id) {
                      $0.following = item
                      $0.remoteIDs = Set(fetched.map(\.id))
                    }
                  }
                  Button("刷新曲目") {
                    retry += 1
                  }
                } label: {
                  Image(systemName: "ellipsis")
                }.fixedSize().controlHint("歌单操作")
              }
            }
          }
          Spacer(minLength: 0)
        }
        if !fetched.isEmpty {
          HStack {
            if item.source != .audius && fetched.count < shelfTotal && scope == .all
              && filter.isEmpty
            {
              Text("已载入 \(fetched.count) / \(shelfTotal) 首")
                .foregroundStyle(.secondary)
                .hoverHint("部分曲目暂未返回。播放和收藏仅包含已载入的曲目。")
              Button(loading ? "正在重试…" : "重试") { retry += 1 }
                .controlSize(.small).disabled(loading)
                .hoverHint(error ?? "重新载入歌单")
            } else {
              Text(summary(tracks, total: shelfTotal)).foregroundStyle(.secondary)
            }
            if pages.total > 1 { TrackPager(pages: pages, select: turnPage).padding(.leading, 4) }
            Spacer()
            options(original)
            filterField
          }
        }
      }.padding(.bottom, 16)
    } else if case .mix(let mix) = page {
      HStack(spacing: 20) {
        Cover(mix.id, 13).frame(width: 134, height: 134)
        VStack(alignment: .leading, spacing: 9) {
          Text(mix.label).font(.system(size: 19, weight: .semibold))
          Text("Audius").foregroundStyle(.secondary)
          HStack {
            playAll(tracks)
            Spacer()
            options(original)
            filterField
          }
        }
      }.padding(.bottom, 21)
    } else {
      HStack {
        if page == .queue && !tracks.isEmpty {
          QueuePlayButton()
          Button {
            locateCurrent.toggle()
          } label: {
            Label("第 \(player.index + 1) / \(tracks.count) 首", systemImage: "scope")
              .monospacedDigit().foregroundStyle(.secondary)
          }.buttonStyle(.plain).hoverHint("定位当前曲目")
        } else if !original.isEmpty {
          playAll(tracks)
        }
        if page == .radio {
          Text("SomaFM   ·   直播").foregroundStyle(.secondary)
        } else if grid && !tracks.isEmpty {
          Text("\(tracks.count) 首").foregroundStyle(.secondary)
        }
        Spacer(minLength: 6)
        if page == .queue && !tracks.isEmpty {
          Button("存为歌单…") { lib.beginPlaylist(tracks) }.buttonStyle(ListActionStyle())
            .hoverHint("按列表顺序新建歌单，重复歌曲只保留第一次出现的位置")
        }
        if page == .queue && !original.isEmpty { clearButton }
        if page == .local {
          if showAlbums, let selectedAlbum {
            Button("‹ 全部专辑") { self.selectedAlbum = nil }
            Text(selectedAlbum).lineLimit(1).fontWeight(.medium)
          } else {
            Picker("", selection: $showAlbums) {
              Text("歌曲").tag(false)
              Text("专辑").tag(true)
            }.labelsHidden().pickerStyle(.segmented).frame(width: 120)
          }
        }
        if page == .queue && original.contains(where: \.needsSource) {
          sourceButton
        }
        if isMetadataSearch && original.isEmpty {
          sourceButton
        }
        if sortable && (!original.isEmpty || !filter.isEmpty || scope != .all) {
          options(original)
          filterField
        }
      }.lineLimit(1).padding(.bottom, sortable ? 8 : 16)
    }
  }
  private func trackActions(_ tracks: [Song], original: [Song]) -> some View {
    HStack(spacing: 8) {
      if !original.isEmpty { playAll(tracks) }
      if page == .recent { clearButton }
      if let list = playlist {
        if list.rule != nil {
          Glyph("slider.horizontal.3", "编辑智能歌单规则", 14) { lib.ruleDraft = list }
        }
        Button {
          selected = highlighted?.matchingID(in: tracks, allowReordering: true).map { [$0] } ?? []
          highlighted = nil
          editing = true
        } label: {
          Label("选择", systemImage: "checklist")
        }.buttonStyle(ListActionStyle()).disabled(tracks.isEmpty).hoverHint("选择歌曲以批量下载或整理")
      }
      if !original.isEmpty || !filter.isEmpty || scope != .all {
        options(original)
        filterField
      }
    }.lineLimit(1).fixedSize()
  }
  private var clearButton: some View {
    Button(page == .queue ? "清空队列…" : "清空记录…") { confirmingClear = true }
      .buttonStyle(ListActionStyle())
      .alert(page == .queue ? "停止播放并清空队列？" : "清空全部最近播放记录？", isPresented: $confirmingClear) {
        Button("取消", role: .cancel) {}
        Button("清空", role: .destructive) {
          if page == .queue {
            player.clearQueue()
          } else {
            lib.data.recent = []
            filter = ""
            scope = .all
          }
        }
      } message: {
        if page == .recent { Text("清空最近播放不会重置歌曲的播放次数。") }
      }
  }
  private func options(_ original: [Song]) -> some View {
    let needsSource =
      page != .downloads && (original.contains(where: \.needsSource) || isMetadataSearch)
    return TrackOptionsMenu(
      scope: restarting($scope), order: orderBinding, album: $showAlbum, plays: $showPlays,
      cover: $showCovers, page: page,
      source: needsSource ? lib.active.map { "切换音源 · " + $0.name + "…" } ?? "选择音源…" : nil
    ) { lib.showSources = true }
  }
  private var sourceButton: some View {
    let name = lib.active?.name ?? "选择音源"
    return Button {
      lib.showSources = true
    } label: {
      Text(name).lineLimit(1).truncationMode(.tail)
    }.buttonStyle(ListActionStyle()).frame(maxWidth: 110, alignment: .trailing)
      .fixedSize(horizontal: true, vertical: true).hoverHint("切换音源 · " + name)
  }
  var filterField: some View {
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.secondary)
      TextField("在歌曲中查找", text: restarting($filter)).textFieldStyle(.plain)
        .focused(filterFocus)
      if !filter.isEmpty {
        Button {
          turnPage(0)
          filter = ""
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }.buttonStyle(.plain).controlHint("清除查找内容")
      }
    }.padding(.horizontal, 11).frame(width: paneWidth < 800 ? 148 : 200)
      .frame(height: 30).background(.primary.opacity(0.055), in: Capsule())
      .overlay {
        Capsule().strokeBorder(
          filterFocus.wrappedValue && !filter.isEmpty ? accent.opacity(0.4) : Color.clear,
          lineWidth: 1.5
        )
        .allowsHitTesting(false)
      }
  }
  var isMetadataSearch: Bool {
    if case .search(_, let p) = page {
      return p != .audius && p != .library
        && (onlineScope == .song || onlineScope == .words || entity != nil)
    }
    return false
  }
  func playAll(_ tracks: [Song]) -> some View {
    Button {
      let playable = page == .downloads ? tracks.filter { lib.downloads.file($0) != nil } : tracks
      if playable.isEmpty {
        lib.notice = "没有找到下载文件，请重新下载。"
      } else {
        player.play(playable, playlistID: playlist?.id)
      }
    } label: {
      Label(page == .radio ? "收听" : "播放全部", systemImage: "play.fill").padding(.horizontal, 8)
    }.buttonStyle(.bordered).controlSize(.large).disabled(tracks.isEmpty)
  }
  var empty: some View {
    let hint: String
    switch page {
    case .missing: hint = "没有发现丢失的文件。"
    case .duplicates: hint = "没有发现疑似重复的录音。"
    case .works: hint = "资料库中还没有匹配的作品。"
    case .local: hint = "这张专辑中没有歌曲。"
    case .list where playlist?.rule != nil: hint = "没有符合条件的歌曲，可编辑规则。"
    case .list: hint = "在歌曲的更多菜单中选「添加到歌单」。"
    case .queue: hint = "选择一首歌曲开始播放。"
    default: hint = AppNetwork.shared.offline ? "这里暂时没有可离线播放的歌曲。" : "未找到歌曲，试试其他关键词或曲库。"
    }
    return ContentUnavailableView(hint, systemImage: "music.note.list")
      .frame(maxWidth: .infinity, minHeight: 265)
  }
}

private struct QueuePlayButton: View {
  @Environment(Player.self) private var player
  var body: some View {
    Button {
      player.toggle()
    } label: {
      Label(
        player.playing ? player.playAction : player.progress.elapsed > 0 ? "继续播放" : "播放",
        systemImage: player.playIcon
      ).padding(.horizontal, 8)
    }.buttonStyle(.bordered).controlSize(.large)
  }
}

struct Albums: View {
  let songs: [Song]
  @Binding var selection: String?
  var body: some View {
    let albums = Dictionary(grouping: songs, by: \.album)
    return LazyVGrid(
      columns: [GridItem(.adaptive(minimum: 134, maximum: 195), spacing: 17)], alignment: .leading,
      spacing: 22
    ) {
      ForEach(
        albums.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self
      ) { name in
        if let tracks = albums[name], let first = tracks.first {
          Button {
            selection = name
          } label: {
            VStack(alignment: .leading, spacing: 5) {
              Cover(first.art, Design.coverRadius, seed: first.coverSeed).aspectRatio(
                1, contentMode: .fit
              ).padding(
                .bottom, 4)
              Text(name).font(.system(size: 14, weight: .semibold))
              Text("\(tracks.count) 首 · \(first.artist)").font(.caption).foregroundStyle(.secondary)
            }.lineLimit(1).contentShape(Rectangle())
          }.buttonStyle(ArtworkButton())
        }
      }
    }
  }
}

struct ArtworkButton: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1).animation(
      .easeOut(duration: 0.14), value: configuration.isPressed)
  }
}

struct ListActionStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    LabelView(configuration: configuration)
  }
  private struct LabelView: View {
    let configuration: ButtonStyleConfiguration
    @State private var hover = false
    var body: some View {
      configuration.label.font(.system(size: 13, weight: .medium))
        .foregroundStyle(
          hover ? Color.primary : Color(nsColor: .secondaryLabelColor)
        )
        .padding(.horizontal, 9).frame(height: 29)
        .background(
          Color.primary.opacity(configuration.isPressed ? 0.14 : hover ? 0.07 : 0), in: Capsule()
        )
        .contentShape(Capsule()).onHover { hover = $0 }
    }
  }
}

// Position distinguishes duplicate tracks in the queue. The ID guards against a replaced row.
struct TrackSelection: Equatable {
  let id: String
  let position: Int

  func matchingID(in songs: [Song], allowReordering: Bool = false) -> String? {
    if songs.indices.contains(position) && songs[position].id == id { return id }
    return allowReordering && songs.contains(where: { $0.id == id }) ? id : nil
  }
}

extension View {
  func trackGestures(selected: Bool, select: @escaping () -> Void, play: @escaping () -> Void)
    -> some View
  {
    contentShape(Rectangle())
      .onTapGesture(count: 2, perform: play)
      .simultaneousGesture(TapGesture().onEnded { select() })
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
      .accessibilityAction { play() }
      .accessibilityAction(named: "选择") { select() }
  }
}

struct SongRow: View {
  @Environment(\.activeAccent) private var accent
  @Environment(Library.self) private var lib
  @Environment(Player.self) private var player
  let page: Page
  let song: Song
  let position: Int
  let columns: TrackColumns?
  var variants: [Song] = []
  var choose: (Song) -> Void = { _ in }
  var multi = false
  var pick: (() -> Void)? = nil
  @Binding var highlighted: TrackSelection?
  var selection: TrackSelection { TrackSelection(id: song.id, position: position) }
  var selected: Bool {
    page == .queue ? highlighted == selection : multi || highlighted?.id == song.id
  }
  func select() { if let pick { pick() } else { highlighted = selection } }
  func play() {
    select()
    if page == .queue && active && (player.playing || player.waiting) { return }
    action()
  }
  let action: () -> Void
  @State private var hover = false
  var rowAction: String { active ? player.playAction : "播放" }
  func toggleOrPlay() {
    if active { player.toggle() } else { action() }
  }
  var active: Bool { page == .queue ? player.index == position : player.current?.id == song.id }
  var body: some View {
    HStack(spacing: 12) {
      Button(action: toggleOrPlay) {
        Group {
          if active && player.waiting && !hover {
            ProgressView().controlSize(.small)
          } else if active && player.playing && !hover {
            PlayingMark(tint: accent).frame(width: 16, height: 16)
          } else if active || hover {
            Image(systemName: active ? player.playIcon : "play.fill")
              .foregroundStyle(active ? accent : Color.primary)
          } else {
            Text(String(format: "%02d", position + 1)).lineLimit(1).minimumScaleFactor(0.6)
              .monospacedDigit().foregroundStyle(
                .secondary)
          }
        }.font(.system(size: 12)).frame(width: 24, height: 36).contentShape(Rectangle())
      }.buttonStyle(.plain).controlHint(rowAction + " " + song.name)
      HStack(spacing: 13) {
        if columns?.cover != false {
          Cover(song.art, 6, seed: song.coverSeed).frame(
            width: 40, height: 40)
        }
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 6) {
            Text(song.name).font(.system(size: 14, weight: active ? .semibold : .medium))
            if variants.count > 1 {
              Menu {
                ForEach(variants) { option in
                  Button {
                    choose(option)
                  } label: {
                    if option.id == song.id {
                      Label(Provider.platform(of: option).rawValue, systemImage: "checkmark")
                    } else {
                      Text(Provider.platform(of: option).rawValue)
                    }
                  }
                }
              } label: {
                Text("\(variants.count) 个来源").font(.caption)
              }
              .menuStyle(.borderlessButton).fixedSize().tint(.secondary)
            } else if case .search(_, .all) = page {
              Text(Provider.platform(of: song).rawValue).font(.system(size: 10))
                .foregroundStyle(.secondary).fixedSize()
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 4))
            }
          }
          if columns?.artist != true {
            Text(song.artist).font(.system(size: 12)).foregroundStyle(.secondary)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
        if page == .queue, let rank = player.priority.firstIndex(of: position) {
          Text(rank == 0 ? "下一首" : "待播 \(rank + 1)").font(.caption)
            .foregroundStyle(.secondary).padding(.horizontal, 7).padding(.vertical, 3)
            .background(.primary.opacity(0.05), in: Capsule())
        }
        if let item = lib.downloads.record(song.id) {
          Image(
            systemName: item.available ? "arrow.down" : "exclamationmark.triangle"
          ).font(.caption).foregroundStyle(.secondary).hoverHint(
            item.available ? "已下载，可离线播放" : "文件已移动，请重新下载")
        } else if lib.downloads.jobs.contains(where: { $0.id == song.id }) {
          Image(systemName: "arrow.down.to.line").foregroundStyle(.secondary).hoverHint(
            "查看已下载中的任务")
        }
        if let columns, columns.artist {
          WorkLink(song: song, album: false).foregroundStyle(.secondary).frame(
            width: columns.artistWidth, alignment: .leading)
        }
        if columns?.album != false {
          Text(song.album).foregroundStyle(.secondary).frame(
            width: columns?.albumWidth ?? 146, alignment: .leading)
        }
        if columns?.plays == true {
          let count = lib.data.plays(song)
          Text(count == 0 ? "" : String(count)).monospacedDigit().font(.system(size: 12))
            .foregroundStyle(.secondary).frame(width: TrackColumns.playsWidth, alignment: .trailing)
            .accessibilityLabel(song.live ? "直播" : "播放 \(count) 次")
        }
      }.frame(height: columns?.rowHeight ?? 56)
        .trackGestures(selected: selected, select: select, play: play)
      Glyph(lib.liked(song) ? "heart.fill" : "heart", lib.liked(song) ? "取消喜欢" : "喜欢", 14) {
        lib.like(song)
      }
      .foregroundStyle(lib.liked(song) ? Color.primary : Color.secondary)
      Text(song.live ? "直播" : clock(song.duration)).monospacedDigit().font(.system(size: 12))
        .foregroundStyle(.secondary).frame(
          width: TrackColumns.timeWidth, height: columns?.rowHeight ?? 56, alignment: .trailing
        )
        .trackGestures(selected: selected, select: select, play: play)
        .accessibilityHidden(true)
      Menu {
        SongMenu(row: self)
      } label: {
        Image(systemName: "ellipsis").frame(width: 24, height: 26).contentShape(Rectangle())
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .frame(width: 24).tint(hover ? Color.primary : Color.secondary).controlHint("歌曲操作")
    }.lineLimit(1).padding(.horizontal, 7).frame(height: columns?.rowHeight ?? 56)
      .background(
        selected
          ? accent.opacity(hover ? 0.17 : 0.12) : Color.primary.opacity(hover ? 0.055 : 0),
        in: RoundedRectangle(cornerRadius: 7)
      )
      .onHover { hover = $0 }.contextMenu { SongMenu(row: self) }
  }
  private struct SongMenu: View {
    let row: SongRow
    var body: some View {
      if row.multi && row.lib.selectedSongs.count > 1 {
        row.batchActions(row.lib.selectedSongs)
      } else {
        row.actions
      }
    }
  }

  @ViewBuilder private func addToPlaylist(_ songs: [Song]) -> some View {
    Menu("添加到歌单") {
      Button("新建歌单…") { lib.beginPlaylist(songs) }
      let lists = lib.data.lists.filter { $0.rule == nil }
      if !lists.isEmpty {
        Divider()
        ForEach(lists) { list in
          Button(list.name) {
            lib.data.collect(songs, into: list.id)
          }.disabled(songs.allSatisfy { lib.contains($0, in: list) })
        }
      }
    }
  }

  @ViewBuilder private func batchActions(_ songs: [Song]) -> some View {
    Button("播放所选的 " + String(songs.count) + " 首歌") {
      if case .list(let id) = page {
        player.play(songs, playlistID: id)
      } else {
        player.play(songs)
      }
    }
    Button("下一首播放") { for song in songs { player.enqueue(song) } }
    Button("加入队尾") { player.append(songs) }
    Divider()
    if songs.allSatisfy(lib.liked) {
      Button("取消喜欢所选歌曲") {
        let ids = Set(songs.map(\.id))
        lib.data.likes.removeAll { ids.contains($0.id) }
      }
    } else {
      Button("添加到「我喜欢」") { lib.data.collect(songs, into: nil) }
    }
    addToPlaylist(songs)
    if songs.contains(where: { $0.supportsDownload }) {
      Divider()
      Button("下载所选歌曲…") { lib.downloads.ask(songs, group: downloadGroup) }
    }
  }

  private var downloadGroup: String? {
    if case .list(let id) = page { return lib.data.lists.first { $0.id == id }?.name }
    if case .shelf(let item) = page { return item.title }
    return nil
  }

  @ViewBuilder private var actions: some View {
    Button(rowAction, action: toggleOrPlay)
    if page == .queue {
      if !active && !player.priority.contains(position) {
        Button("优先播放") { player.prioritize(position) }
      }
    } else {
      Button("下一首播放") { player.enqueue(song) }
    }
    Button("加入队尾") { player.append([song]) }

    Divider()
    Button(lib.liked(song) ? "取消喜欢" : "喜欢") { lib.like(song) }
    addToPlaylist([song])

    Divider()
    let lists = lib.data.lists.filter { lib.contains(song, in: $0) }
    let artist = !song.live && !song.artist.isEmpty
    let album = !song.live && !song.album.isEmpty
    if artist || album || !lists.isEmpty {
      Menu("前往") {
        if artist { Button("艺人") { lib.go(.works(song.artist, "")) } }
        if album { Button("专辑") { lib.go(.works(song.albumOwner, song.album)) } }
        if artist {
          Button("搜索艺人") { lib.go(.search(song.artist, Provider.platform(of: song))) }
        }
        if !lists.isEmpty {
          if artist || album { Divider() }
          Section("所在歌单") {
            ForEach(lists) { list in Button(list.name) { lib.go(.list(list.id)) } }
          }
        }
      }
    }
    Menu("歌曲选项") {
      if !song.live {
        Button("设置搜索别名…") {
          lib.aliasName = lib.data.aliases?[song.id] ?? ""
          lib.aliasSong = song
        }
        Divider()
      }
      Section("连播时跳过") {
        Button(player.blocks.songs[song.id] == nil ? "屏蔽这首歌" : "解除歌曲屏蔽") {
          player.blocks.songs[song.id] =
            player.blocks.songs[song.id] == nil ? song.name + " · " + song.artist : nil
        }
        if !song.artist.isEmpty {
          Button(player.blocks.artists.contains(song.artist) ? "解除艺人屏蔽" : "屏蔽这位艺人") {
            if !player.blocks.artists.insert(song.artist).inserted {
              player.blocks.artists.remove(song.artist)
            }
          }
        }
      }
    }

    if song.supportsDownload {
      Divider()
      DownloadActions(store: lib.downloads, song: song, group: downloadGroup)
    } else if song.local, let url = song.url {
      Divider()
      if !FileManager.default.isReadableFile(atPath: url.path) {
        Button("重新定位文件…") { lib.relocate(song, player: player) }
      } else {
        Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
      }
    }

    if page == .queue {
      Divider()
      Button("从队列移除") {
        if player.queue.indices.contains(position), player.queue[position].id == song.id {
          player.remove(at: position)
        }
      }
    } else if page == .recent {
      Divider()
      Button("从最近播放移除") { lib.data.recent.removeAll { $0.id == song.id } }
    } else if case .list(let id) = page,
      lib.data.lists.contains(where: { $0.id == id && $0.rule == nil })
    {
      Divider()
      Button("从歌单移除") {
        if let i = lib.data.lists.firstIndex(where: { $0.id == id }) {
          lib.data.lists[i].songs.removeAll { $0.id == song.id }
        }
      }
    } else if page == .local {
      Divider()
      Button("从资料库移除") { lib.data.local.removeAll { $0.id == song.id } }
    }
  }
}
