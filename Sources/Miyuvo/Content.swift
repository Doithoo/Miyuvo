import SwiftUI

// State for the open page only. Never write searches or transient selections to disk.
struct WindowList {
  let page: Page
  let position: ListPosition
  let highlighted: TrackSelection?
  let selected: Set<String>
  let selectedAlbum: WorkKey?
  let onlineScope, localScope: LocalScope
  let entity: SearchEntity?
  let workFilter: WorkFilter
  let editing: Bool

  // Keep one page of already resolved metadata, never the images or row views.
  struct Results {
    let session: ObjectIdentifier
    let songs: [Song]
    let hits: SearchHits
    let entities: [SearchEntity]
    let total: Int
  }
  let results: Results?
}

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
  @State private var loading: Bool

  @State private var resumed = false
  init(page: Page, paneWidth: CGFloat, saved: WindowList? = nil) {
    self.page = page
    self.paneWidth = paneWidth
    _loading = State(initialValue: page.needsFetch)
    if let saved, saved.page == page {
      _resumed = State(initialValue: true)
      _filter = State(initialValue: saved.position.filter)
      _scope = State(initialValue: saved.position.scope)
      _order = State(initialValue: saved.position.order)
      _trackPage = State(initialValue: saved.position.pageIndex)
      _selectedAlbum = State(initialValue: saved.selectedAlbum)
      _highlighted = State(initialValue: saved.highlighted)
      _selected = State(initialValue: saved.selected)
      _onlineScope = State(initialValue: saved.onlineScope)
      _localScope = State(initialValue: saved.localScope)
      _entity = State(initialValue: saved.entity)
      _editing = State(initialValue: saved.editing)
      _workFilter = State(
        initialValue: saved.workFilter == .online && AppNetwork.shared.offline
          ? .library : saved.workFilter)
      if let results = saved.results, results.session == ObjectIdentifier(AppNetwork.shared.session)
      {
        _loading = State(initialValue: false)
        _fetched = State(initialValue: results.songs)
        _hits = State(initialValue: results.hits)
        _entities = State(initialValue: results.entities)
        _shelfTotal = State(initialValue: results.total)
      }
    }
  }
  @State private var error: String?
  @State private var retry = 0
  @AppStorage("showAlbums") private var showAlbums = false
  @State private var selectedAlbum: WorkKey?
  @State private var position = TrackPosition()
  private var anchor: Int? {
    get { position.anchor }
    nonmutating set { position.anchor = newValue }
  }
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
      return ("tray.and.arrow.down", "还没有已下载的音乐", "在歌曲菜单中选择「下载到本机」，离线时也能收听。")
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
      return Song.albumOrder(lib.data.local.filter { WorkKey($0) == selectedAlbum })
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
            Menu("所选操作") {
              SelectionActions(songs: batch, page: page, group: playlist?.name)
            }.fixedSize()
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
          // Avoid constructing complex menu/drag targets mid-scroll on bounded pages.
          let rows = ForEach(pages.visible, id: \.self) { i in
            // One child per track lets the lazy stack skip off-screen rows, including disc headers.
            VStack(alignment: .leading, spacing: 0) {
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
                    if page != .queue && flags.contains(.shift),
                      let j = highlighted?.resolved(in: tracks, queue: false)?.position,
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
                  play(tracks, at: i)
                }.draggable(
                  lib.drag(
                    selected.contains(tracks[i].id)
                      ? tracks.filter { selected.contains($0.id) } : [tracks[i]])
                ) { Text(tracks[i].name).padding(8).background(.regularMaterial, in: Capsule()) }
              }
            }
          }
          Group {
            if paginated {
              VStack(spacing: 0) { rows }.scrollTargetLayout()
            } else {
              LazyVStack(spacing: 0) { rows }.scrollTargetLayout()
            }
          }
          .onChange(of: lib.page == page && !lib.listening && !editing && page != .missing, initial: true) { _, visible in
            if visible { lib.guide.offer(.tracks) }
          }
          .focusable().focusEffectDisabled().focused($rowsFocused)
          .onKeyPress(keys: [.upArrow, .downArrow, .return]) { key in
            guard lib.page == page, !tracks.isEmpty, !editing, !lib.listening else {
              return .ignored
            }
            let i = highlighted?.resolved(in: tracks, queue: page == .queue)?.position
            if key.key == .return {
              guard let i else { return .ignored }
              play(tracks, at: i)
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
            HStack {
              Button("重试") { retry += 1 }
              if case .shelf(let item) = page, item.source == .audius {
                Button("网络电台") { lib.go(.radio) }
                Button("添加本地音乐…") { lib.chooseFiles() }
              }
            }
          }.frame(maxWidth: .infinity).padding(.vertical, 30)
        }
      }.padding(.horizontal, inset).padding(.top, Design.pageTop).padding(.bottom, Layout.endSpace)
        .frame(
          maxWidth: .infinity, alignment: .leading
        ).id("trackListTop")
        .background {
          WindowOffset(page: page, ready: !loading, enabled: rememberScroll) {
            let keepResults = page.needsFetch && page.requiresNetwork && !loading && error == nil
            lib.windowList = WindowList(
              page: page,
              position: ListPosition(
                id: nil, filter: filter, scope: scope, order: order, pageIndex: pages.index),
              highlighted: highlighted, selected: selected, selectedAlbum: selectedAlbum,
              onlineScope: onlineScope, localScope: localScope, entity: entity,
              workFilter: workFilter,
              editing: editing,
              results: keepResults
                ? WindowList.Results(
                  session: ObjectIdentifier(AppNetwork.shared.session), songs: fetched, hits: hits,
                  entities: entities, total: shelfTotal) : nil)
          }
        }
    }
    let scrolled = list.modifier(TrackScroll(position: position))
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
      if resumed {
        if lib.windowList?.page == page { lib.windowList = nil }
        if !loading {
          highlighted = highlighted?.resolved(in: tracks, queue: page == .queue)
          selected.formIntersection(tracks.map(\.id))
          lib.selectedSongs = tracks.filter {
            selected.isEmpty ? $0.id == highlighted?.id : selected.contains($0.id)
          }
        }
        return
      }
      if paginated, rememberScroll, let previous = lib.lastPosition(page),
        previous.id != nil || previous.pageIndex > 0 || !previous.filter.isEmpty
          || previous.scope != .all || previous.order != TrackOrder()
      {
        filter = previous.filter
        scope = previous.scope
        order = previous.order
        restoring = previous
      }
    }.onChange(of: restoring != nil && !loading) {
      if let restoring { restoreAnchor(restoring, in: tracks) }
    }
    .onChange(of: loading ? nil : tracks.map(\.id)) {
      guard !loading, restoring == nil else { return }
      selected.formIntersection(tracks.map(\.id))
      if let old = highlighted {
        highlighted = old.resolved(in: tracks, queue: page == .queue)
        if let row = highlighted?.position, row != old.position {
          if paginated { trackPage = TrackPages.page(containing: row) }
          anchor = row
        }
      }
      if lib.page == page {
        lib.selectedSongs = tracks.filter {
          selected.isEmpty ? $0.id == highlighted?.id : selected.contains($0.id)
        }
      }
    }
    .onChange(of: pages.total) {
      if !loading && restoring == nil && trackPage >= pages.total { turnPage(pages.total - 1) }
    }
    .modifier(
      ListExit(page: page) {
        if rememberScroll && (page == .recent || page == .likes) { storePosition(tracks, pages) }
        if rowsFocused { rowsFocused = false }
        if highlighted != nil { highlighted = nil }
        if !selected.isEmpty { selected = [] }
      }
    )
    .onDisappear {
      if lib.page == page { lib.selectedSongs = [] }
      storePosition(tracks, pages)
    }
    return positioned.overlay {
      if let emptyLibrary, !lib.importing, !loading, error == nil {
        MusicEmptyState(
          symbol: emptyLibrary.symbol, title: emptyLibrary.title, hint: emptyLibrary.hint
        )
        .allowsHitTesting(false)
      } else if tracks.isEmpty && !loading && !lib.importing && error == nil && entities.isEmpty {
        if AppNetwork.shared.offline && !songs.isEmpty && original.isEmpty {
          MusicEmptyState.offline.allowsHitTesting(false)
        } else if sortable && (!term.isEmpty || scope != .all) {
          MusicEmptyState(symbol: "magnifyingglass", title: "没有匹配的歌曲", hint: "") {
            filter = ""
            scope = .all
          }
        } else if page != .downloads {
          empty.allowsHitTesting(false)
        }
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
    .task(id: retry) {
      if page.needsFetch && (loading || retry != 0) { await fetch() }
    }
    .onChange(of: AppNetwork.shared.route) { _, _ in retry += 1 }
  }

  private func storePosition(_ tracks: [Song], _ pages: TrackPages) {
    if paginated, restoring == nil {
      lib.storePosition(
        rememberScroll
          ? ListPosition(
            id: anchor.flatMap { pages.visible.contains($0) ? tracks[$0].id : nil },
            filter: filter, scope: scope, order: order, pageIndex: pages.index) : nil, on: page)
    }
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
      if highlighted == nil { turnPage(0) }
    }
  }
  private var orderBinding: Binding<TrackOrder> {
    Binding(
      get: { order },
      set: { next in
        lib.sort(page, from: order, to: next)
        order = next
        if highlighted == nil { turnPage(0) }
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
      let inventory = lib.downloads.inventory(rows)
      let missing = rows.count - inventory.songs.count
      bytes = inventory.bytes
      if missing > 0 {
        var parts = ["\(inventory.songs.count) 首可播放", "\(missing) 首待修复"]
        if inventory.bytes > 0 {
          parts.append(ByteCountFormatter.string(fromByteCount: inventory.bytes, countStyle: .file))
        }
        return parts.joined(separator: "  ·  ")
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
            HStack(spacing: 6) {
              Text(song.name).font(.system(size: 14, weight: .medium))
              TrackDownloadBadge(store: lib.downloads, song: song)
            }
            Text(song.artist).font(Design.detail).foregroundStyle(.secondary)
          }.frame(maxWidth: .infinity, alignment: .leading)
          Text(song.album).foregroundStyle(.secondary).frame(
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
            Menu(preferredPlatform.isEmpty ? "自动匹配平台" : "优先平台 · " + preferredPlatform) {
              Button("自动匹配平台") { preferredPlatform = "" }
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
                MoreActions("歌单操作") {
                  Button("加入队尾") { player.append(tracks) }
                  let plan = lib.downloads.candidates(tracks)
                  if !plan.fresh.isEmpty || !plan.duplicates.isEmpty {
                    Button("下载可用的 \(plan.fresh.count + plan.duplicates.count) 首…") {
                      lib.downloads.ask(tracks, group: item.title)
                    }
                  }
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
                }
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
            Text(selectedAlbum.title).lineLimit(1).fontWeight(.medium)
              .hoverHint(selectedAlbum.artist + " · " + selectedAlbum.title)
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
      !page.requiresSavedFile && (original.contains(where: \.needsSource) || isMetadataSearch)
    return TrackOptionsMenu(
      scope: restarting($scope), order: orderBinding, album: $showAlbum, plays: $showPlays,
      cover: $showCovers, page: page,
      source: needsSource ? lib.active.map { "切换播放音源 · " + $0.name + "…" } ?? "选择播放音源…" : nil
    ) { lib.showSources = true }
  }
  private var sourceButton: some View {
    let name = lib.active?.name ?? "选择播放音源"
    return Button {
      lib.showSources = true
    } label: {
      Text(name).lineLimit(1).truncationMode(.tail)
    }.buttonStyle(ListActionStyle()).frame(maxWidth: 110, alignment: .trailing)
      .fixedSize(horizontal: true, vertical: true).hoverHint("切换播放音源 · " + name)
  }
  var filterField: some View {
    SearchBox(role: .tracks, text: restarting($filter), width: paneWidth < 800 ? 148 : 200)
  }
  var isMetadataSearch: Bool {
    if case .search(_, let p) = page {
      return p != .audius && p != .library
        && (onlineScope == .song || onlineScope == .words || entity != nil)
    }
    return false
  }
  private func play(_ tracks: [Song], at position: Int) {
    if page == .missing && tracks.indices.contains(position) && tracks[position].local {
      lib.relocate(tracks[position], player: player)
    } else if page == .queue {
      player.select(position)
    } else if page.requiresSavedFile {
      player.playDownloads(tracks, at: position)
    } else {
      player.play(tracks, at: position, playlistID: playlist?.id)
    }
  }
  func playAll(_ tracks: [Song]) -> some View {
    Button {
      if page.requiresSavedFile {
        player.playDownloads(tracks)
      } else {
        player.play(tracks, playlistID: playlist?.id)
      }
    } label: {
      Label(page == .radio ? "收听" : "播放全部", systemImage: "play.fill").padding(.horizontal, 8)
    }.buttonStyle(.bordered).controlSize(.large).disabled(
      tracks.isEmpty || (page.requiresSavedFile && lib.downloads.playable(tracks).isEmpty))
  }
  var empty: some View {
    switch page {
    case .missing:
      return MusicEmptyState(symbol: "checkmark.circle", title: "没有发现丢失的文件", hint: "")
    case .duplicates:
      return MusicEmptyState(symbol: "checkmark.circle", title: "没有发现疑似重复的录音", hint: "")
    case .works:
      return MusicEmptyState(symbol: "music.note.list", title: "还没有匹配的作品", hint: "收藏或导入音乐后，可在这里浏览。")
    case .local:
      return MusicEmptyState(symbol: "square.stack", title: "这张专辑中没有歌曲", hint: "返回全部专辑，或导入本地音乐。")
    case .list where playlist?.rule != nil:
      return MusicEmptyState(symbol: "sparkles", title: "没有符合条件的歌曲", hint: "编辑智能歌单规则，或向资料库添加音乐。")
    case .list:
      return MusicEmptyState(symbol: "music.note.list", title: "歌单还是空的", hint: "右键点按歌曲，选择「添加到歌单」。")
    case .queue:
      return MusicEmptyState(symbol: "list.bullet", title: "播放队列为空", hint: "双击一首歌开始播放，或右键选「加入队尾」。")
    case .search:
      return MusicEmptyState(symbol: "magnifyingglass", title: "没有匹配的结果", hint: "换个关键词或搜索范围再试。")
    default:
      return AppNetwork.shared.offline ? MusicEmptyState.offline : MusicEmptyState(symbol: "music.note.list", title: "暂时没有歌曲", hint: "试试其他歌单或浏览平台。")
    }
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
  @Binding var selection: WorkKey?
  var body: some View {
    let groups = WorkKey.groups(songs, albums: true)
    LazyVGrid(
      columns: [
        GridItem(.adaptive(minimum: 138, maximum: 192), spacing: Design.gridGap, alignment: .top)
      ], spacing: 24
    ) {
      ForEach(groups.keys.sorted(by: WorkKey.ordered), id: \.self) { key in
        Button {
          selection = key
        } label: {
          WorkCover(key: key, songs: groups[key] ?? [], albums: true)
        }.buttonStyle(ArtworkButton())
      }
    }
  }
}

struct MusicEmptyState: View {
  let symbol, title, hint: String
  var clear: (() -> Void)?
  static var offline: Self {
    Self(symbol: "wifi.slash", title: "没有可离线播放的歌曲", hint: "离线时只能播放本地音乐和已下载的文件。")
  }
  var body: some View {
    VStack(spacing: 10) {
      Image(systemName: symbol).font(.system(size: 42, weight: .light))
        .foregroundStyle(.tertiary).padding(.bottom, 4)
      Text(title).font(.system(size: 17, weight: .semibold))
      if !hint.isEmpty { Text(hint).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
      if let clear { Button("清除筛选", action: clear) }
    }.multilineTextAlignment(.center).frame(maxWidth: .infinity)
      .padding(.bottom, Layout.indicatorBottom)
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
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
      let opacity = ControlHover<Capsule>.opacity(
        enabled: enabled, hovering: hover, pressed: configuration.isPressed,
        increased: contrast == .increased)
      configuration.label.font(.system(size: 13, weight: .medium))
        .foregroundStyle(
          enabled && hover ? Color.primary : Color(nsColor: .secondaryLabelColor)
        )
        .padding(.horizontal, 9).frame(height: 29)
        .background(Color.primary.opacity(opacity), in: Capsule())
        .modifier(ControlTracking(shape: Capsule(), hovering: $hover))
        .opacity(enabled ? 1 : 0.45)
    }
  }
}

// Position distinguishes duplicate tracks in the queue. The ID guards against a replaced row.
struct TrackSelection: Hashable {
  let id: String
  let position: Int

  func resolved(in songs: [Song], queue: Bool) -> Self? {
    if songs.indices.contains(position), songs[position].id == id { return self }
    guard !queue, let index = songs.firstIndex(where: { $0.id == id }) else { return nil }
    return Self(id: id, position: index)
  }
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

// The page has at most 50 rows. Keep their geometry stable while filling in
// only artwork that has reached the viewport (plus a few rows of look-ahead).
private struct TrackArtwork: View {
  let song: Song
  @State private var nearby = false
  @State private var result: (key: String, image: NSImage?)?

  var body: some View {
    let key = song.art
    let request = Cover.Request(key: key, pixels: 96)
    let loaded = result?.key == key
    let cover = loaded ? result?.image : Cover.cached(request)
    let needsImage = cover == nil && !key.isEmpty
    ZStack {
      if let cover {
        Image(nsImage: cover).resizable().scaledToFill()
      } else if key.isEmpty || loaded {
        AlbumPrint(name: song.coverSeed.isEmpty ? key : song.coverSeed)
      } else {
        Color.primary.opacity(0.04)
      }
    }
    .frame(width: 40, height: 40)
    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    .onGeometryChange(for: Bool.self) { proxy in
      // A loaded image stays with this row. Only misses need viewport tracking.
      guard needsImage else { return false }
      guard let visible = proxy.bounds(of: .scrollView) else { return true }
      return visible.insetBy(dx: 0, dy: -140)
        .intersects(CGRect(origin: .zero, size: proxy.size))
    } action: {
      nearby = $0
    }
    .task(id: nearby ? request : nil) {
      guard nearby, needsImage else { return }
      let image = await Cover.load(key, pixels: request.pixels)
      guard !Task.isCancelled else { return }
      result = (key, image)
    }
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
    if active
      && (!page.requiresSavedFile || player.playing || player.waiting || player.route == "已下载"
        || player.downloadsOnly.contains(song.id))
    {
      player.toggle()
    } else {
      action()
    }
  }
  var active: Bool { page == .queue ? player.index == position : player.current?.id == song.id }
  var body: some View {
    HStack(spacing: 12) {
      Button(action: toggleOrPlay) {
        Group {
          if active && player.waiting && !hover {
            CancelLoadingMark(size: 17)
          } else if active && player.playing && !hover {
            ListPlayingMark(page: page, tint: accent)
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
        .disabled(
          page.requiresSavedFile && lib.downloads.file(song) == nil && !(active && player.playing))
      HStack(spacing: 13) {
        if columns?.cover != false {
          TrackArtwork(song: song)
        }
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 6) {
            Text(song.name).font(.system(size: 14, weight: active ? .semibold : .medium))
            TrackDownloadBadge(store: lib.downloads, song: song)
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
                Text("\(variants.count) 个平台").font(.caption)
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
            WorkLink(song: song, album: false).font(.system(size: 12)).foregroundStyle(.secondary)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
        if page == .queue, let rank = player.priority.firstIndex(of: position) {
          Text(rank == 0 ? "下一首" : "待播 \(rank + 1)").font(.caption)
            .foregroundStyle(.secondary).padding(.horizontal, 7).padding(.vertical, 3)
            .background(.primary.opacity(0.05), in: Capsule())
        }
        if let columns, columns.artist {
          WorkLink(song: song, album: false).foregroundStyle(.secondary).frame(
            width: columns.artistWidth, alignment: .leading)
        }
        if columns?.album != false {
          WorkLink(song: song, album: true).foregroundStyle(.secondary).frame(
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
      TrackLikeButton(library: lib, song: song, size: 14)
      Text(song.live ? "直播" : clock(song.duration)).monospacedDigit().font(.system(size: 12))
        .foregroundStyle(.secondary).frame(
          width: TrackColumns.timeWidth, height: columns?.rowHeight ?? 56, alignment: .trailing
        )
        .trackGestures(selected: selected, select: select, play: play)
        .accessibilityHidden(true)
      MoreActions("歌曲操作") { SongMenu(row: self) }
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
        SelectionActions(songs: row.lib.selectedSongs, page: row.page, group: row.downloadGroup)
      } else {
        row.actions
      }
    }
  }

  private var downloadGroup: String? {
    if case .list(let id) = page { return lib.data.lists.first { $0.id == id }?.name }
    if case .shelf(let item) = page { return item.title }
    return nil
  }

  @ViewBuilder private var actions: some View {
    Button(rowAction, action: toggleOrPlay).disabled(
      page.requiresSavedFile && lib.downloads.file(song) == nil && !(active && player.playing))
    if page.requiresSavedFile && !song.local && lib.downloads.file(song) == nil
      && !AppNetwork.shared.offline
    {
      Button("在线播放") { player.play([song]) }
    }
    if page == .queue {
      if !active && !player.priority.contains(position) {
        Button("优先播放") { player.prioritize(position) }
      }
    } else {
      Button("下一首播放") {
        player.queueSelection([song], next: true, fromDownloads: page.requiresSavedFile)
      }
      .disabled(page.requiresSavedFile && lib.downloads.file(song) == nil)
    }
    Button("加入队尾") {
      player.queueSelection([song], next: false, fromDownloads: page.requiresSavedFile)
    }
    .disabled(page.requiresSavedFile && lib.downloads.file(song) == nil)

    Divider()
    Button(lib.liked(song) ? "取消喜欢" : "喜欢") { lib.like(song) }
    AddToPlaylist(songs: [song])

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

private struct ListExit: ViewModifier {
  @Environment(Library.self) private var library
  let page: Page
  let leave: () -> Void
  func body(content: Self.Content) -> some View {
    content.onChange(of: library.page) { previous, _ in
      if previous == page { leave() }
    }
  }
}

extension Page {
  fileprivate var needsFetch: Bool {
    switch self {
    case .selection, .mix, .shelf, .search: true
    default: false
    }
  }
}

// Scrolling writes a new anchor for each row crossed. Only the scroll modifier
// reads that binding during layout. Selection and restoration use it on demand.
@MainActor @Observable private final class TrackPosition {
  var anchor: Int?
}

private struct TrackScroll: ViewModifier {
  @Bindable var position: TrackPosition
  func body(content: Self.Content) -> some View {
    content.scrollPosition(id: $position.anchor, anchor: .top)
  }
}

private struct ListPlayingMark: View {
  @Environment(Library.self) private var library
  let page: Page
  let tint: Color
  @State private var onScreen = false

  var body: some View {
    // AppKit's visibleRect can be nonempty outside a SwiftUI scroll viewport.
    // Observe only the playing row, and only crossings of the viewport edge.
    if library.page == page && !library.listening {
      Color.clear.frame(width: 16, height: 16)
        .overlay { if onScreen { PlayingMark(tint: tint) } }
        .onGeometryChange(for: Bool.self) { proxy in
          guard let visible = proxy.bounds(of: .scrollView) else { return true }
          return visible.intersects(CGRect(origin: .zero, size: proxy.size))
        } action: { onScreen = $0 }
    }
  }
}
