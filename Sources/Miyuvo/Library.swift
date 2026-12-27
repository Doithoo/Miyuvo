import SwiftUI

enum Page: Hashable {
  case discover, browse, charts, radio, local, likes, recent, downloads
  case shelf(Shelf)
  case list(String)
  case mix(Mix)
  case search(String, Provider)
  case memories
  case selection(SelectionMix)
  case queue
  case directories(Bool)
  case works(String, String)
  case duplicates, missing
  var requiresSavedFile: Bool { self == .downloads || self == .missing }
  var requiresNetwork: Bool {
    switch self {
    case .search(_, .library): return false
    case .charts, .browse, .shelf, .mix, .radio, .search: return true
    default: return false
    }
  }
  var title: String {
    switch self {
    case .memories: return "音乐足迹"
    case .selection(let mix): return mix.rawValue
    case .directories(let albums): return albums ? "专辑" : "艺人"
    case .works(let artist, let album): return album.isEmpty ? artist : album
    case .duplicates: return "可能重复的录音"
    case .missing: return "找不到的文件"
    case .discover: return "主页"
    case .browse: return "歌单广场"
    case .charts: return "排行榜"
    case .shelf(let shelf): return shelf.chart ? "榜单详情" : "歌单详情"
    case .radio: return "网络电台"
    case .downloads: return "已下载"
    case .local: return "本地音乐"
    case .likes: return "我喜欢"
    case .recent: return "最近播放"
    case .list: return "我的歌单"
    case .mix(let mix): return mix.name
    case .search: return "搜索结果"
    case .queue: return "播放队列"
    }
  }
}

struct CollectionData: Codable {
  static let recentLimit = 30
  // Newest first. A replay replaces the old metadata without using another slot.
  static func recentTracks(_ history: [Song], playing: Song? = nil) -> [Song] {
    var seen = Set<String>()
    var tracks = [Song]()
    if let playing {
      tracks.append(playing)
      seen.insert(playing.id)
    }
    for song in history where seen.insert(song.id).inserted {
      tracks.append(song)
      if tracks.count == recentLimit { break }
    }
    return tracks
  }

  var local = [Song]()
  var likes = [Song]()
  var recent = [Song]()
  var lists = [Playlist]()
  var last: Song? = nil
  // Optional so libraries created before play tracking decode without migration.
  var playCounts: [String: Int]?
  var aliases: [String: String]?
  var moments: [Moment]?
  var listens: [Listen]?
  var skipped: [String: Int]?
  func plays(_ song: Song) -> Int { max(0, playCounts?[song.id] ?? 0) }
  mutating func countPlay(_ song: Song) {
    guard !song.live else { return }
    let count = plays(song)
    if playCounts == nil { playCounts = [:] }
    if count < Int.max { playCounts?[song.id] = count + 1 }
  }

  mutating func merge(_ playlists: [Playlist]) {
    for list in playlists {
      if let index = lists.firstIndex(where: { $0.id == list.id }) {
        var positions = [String: Int]()
        for (i, song) in lists[index].songs.enumerated() { positions[song.id] = i }
        for song in list.songs {
          if let i = positions[song.id] {
            if song.needsSource { lists[index].songs[i] = song }
          } else {
            positions[song.id] = lists[index].songs.count
            lists[index].songs.append(song)
          }
        }
      } else {
        lists.append(list)
      }
    }
  }

  func otherVersion(of song: Song) -> Song? {
    let title = song.name.lowercased()
    guard !title.isEmpty else { return nil }
    return (local + recent + lists.flatMap(\.songs) + likes).first {
      $0.id != song.id && $0.name.lowercased() == title && !$0.artist.isEmpty
        && $0.artist != song.artist && ($0.local || $0.needsSource)
    }
  }

  func search(_ term: String) -> [Song] {
    var seen = Set<String>()
    return (local + likes + lists.flatMap(\.songs) + recent).filter {
      seen.insert($0.id).inserted
        && LocalMatch.matches($0, term: term)
    }
  }
}

enum FallbackMove {
  case up, down, first, last

  func destination(from index: Int, count: Int) -> Int? {
    guard (0..<count).contains(index) else { return nil }
    let target = switch self {
    case .up: index - 1
    case .down: index + 1
    case .first: 0
    case .last: count - 1
    }
    return target != index && (0..<count).contains(target) ? target : nil
  }
}

@Observable @MainActor final class Library {
  // Commands and the window toolbar only need these transitions, not the
  // destination or every mutation of the back and forward stacks.
  private(set) var page = Page.discover {
    didSet {
      let queue = page == .queue
      if onQueuePage != queue { onQueuePage = queue }
      let browse = [.discover, .browse, .charts].contains(page)
      if exploring != browse { exploring = browse }
    }
  }
  private var onQueuePage = false
  private(set) var exploring = true
  // Listening leaves the browsed page and its navigation stacks intact.
  // After eviction, rebuild only the visible immersive page. Keep the saved
  // browser state intact until the user actually returns to that page.
  var deferredBrowser = false
  var listening = false {
    didSet {
      if listening && !oldValue { UsageCounts.shared.use(.immersive) }
      if !listening {
        listeningPanel = nil
        deferredBrowser = false
      }
      wakeControls()
    }
  }
  enum ListeningPanel { case pulse, lyrics, volume, information }
  private(set) var listeningPanel: ListeningPanel? { didSet { wakeControls() } }

  func presentation(_ panel: ListeningPanel) -> Binding<Bool> {
    Binding(
      get: { self.listeningPanel == panel },
      set: { visible in
        if visible && self.listening {
          self.listeningPanel = panel
        } else if self.listeningPanel == panel {
          // A late dismissal must leave a newly opened panel alone.
          self.listeningPanel = nil
        }
      })
  }

  func cancelListening() {
    if listeningPanel != nil { listeningPanel = nil } else { listening = false }
  }

  var controlsIdle = false
  @ObservationIgnored private var restTask: Task<Void, Never>?
  @ObservationIgnored private var lastInput = Date.distantPast
  func wakeControls() {
    lastInput = Date()
    controlsIdle = false
    guard listening, listeningPanel == nil, restTask == nil else { return }
    restTask = Task { [weak self] in
      defer { if !Task.isCancelled { self?.restTask = nil } }
      while !Task.isCancelled, let self, self.listening, self.listeningPanel == nil {
        let delay = 5 + self.lastInput.timeIntervalSinceNow
        if delay <= 0 {
          self.controlsIdle = true
          break
        }
        try? await Task.sleep(for: .seconds(min(5, delay)))
      }
    }
  }
  private var queueFromListening = false
  private var listeningOverQueue = false
  var wide = false
  var queuePanel = false
  @ObservationIgnored var dragged: [Song] = []
  @ObservationIgnored private(set) var draggedFromDownloads = false
  let dragKey = UUID().uuidString
  func drag(_ songs: [Song]) -> String {
    dragged = songs
    draggedFromDownloads = page.requiresSavedFile
    return dragKey
  }
  var showingQueue: Bool { queuePanel || (onQueuePage && !listening) }
  var queueAction: String { showingQueue ? "收起播放队列" : "查看播放队列" }
  func toggleQueue() {
    if queuePanel || (wide && page != .queue) {
      queuePanel.toggle()
      return
    }
    if showingQueue {
      if listeningOverQueue {
        listeningOverQueue = false
        listening = true
        return
      }
      let restore = queueFromListening
      back()
      if page == .queue { go(.discover) }
      listening = restore
    } else if page == .queue {
      listeningOverQueue = true
      listening = false
    } else {
      let restore = listening
      go(.queue)
      queueFromListening = restore
    }
  }
  var canGoBack: Bool { listening || hasPast }
  let downloads: Downloads
  let discovery = Discovery()
  private(set) var hasPast = false
  private(set) var hasFuture = false
  @ObservationIgnored private(set) var past = [Page]() {
    didSet { if hasPast != !past.isEmpty { hasPast = !past.isEmpty } }
  }
  @ObservationIgnored private(set) var future = [Page]() {
    didSet { if hasFuture != !future.isEmpty { hasFuture = !future.isEmpty } }
  }
  func back() {
    if listening {
      listening = false
      return
    }
    while let target = past.popLast() {
      guard valid(target) else { continue }
      future.append(page)
      show(target)
      return
    }
  }
  func forward() {
    while let target = future.popLast() {
      guard valid(target) else { continue }
      past.append(page)
      show(target)
      return
    }
  }
  private func valid(_ target: Page) -> Bool {
    if case .list(let id) = target { return data.lists.contains { $0.id == id } }
    return true
  }
  private func show(_ target: Page) {
    clearWindowPosition()
    guide.dismiss(.tracks)
    if !selectedSongs.isEmpty { selectedSongs = [] }
    queueFromListening = false
    listeningOverQueue = false
    if listening { listening = false }
    page = target
    if case .search(let term, let catalog) = target {
      query = searchDefaults?.bool(forKey: "clearSearch") == true ? "" : term
      if !AppNetwork.shared.offline { provider = catalog }
    } else if !query.isEmpty {
      query = ""
    }
  }
  func saveShelf(_ shelf: Shelf, songs: [Song]) {
    guard !songs.isEmpty else { return }
    if !data.lists.contains(where: { $0.id == shelf.id }) {
      data.lists.append(
        Playlist(id: shelf.id, name: shelf.title, songs: songs, remoteIDs: Set(songs.map(\.id))))
    }
    go(.list(shelf.id))
  }
  func missingFromSavedShelf(_ shelf: Shelf, songs: [Song]) -> [Song] {
    guard let saved = data.lists.first(where: { $0.id == shelf.id && $0.rule == nil }) else {
      return []
    }
    var known = Set(saved.songs.map(\.id))
    if saved.following != nil { known.formUnion(saved.remoteIDs ?? []) }
    return songs.filter { known.insert($0.id).inserted }
  }

  func completeSavedShelf(_ shelf: Shelf, songs: [Song]) {
    let missing = missingFromSavedShelf(shelf, songs: songs)
    guard !missing.isEmpty, let index = data.lists.firstIndex(where: { $0.id == shelf.id }) else {
      return
    }
    data.lists[index].songs.append(contentsOf: missing)
    go(.list(shelf.id))
  }
  let searchFocus = SearchFocus()
  @ObservationIgnored var focusWhenReady = false
  func focusSearch() {
    if listening {
      focusWhenReady = true
      listening = false
      return
    }
    guard let field = searchFocus.toolbar, let window = field.window else {
      focusWhenReady = true
      return
    }
    focusWhenReady = false
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(field)
    field.selectText(nil)
  }
  var scene = Mix.byTime(Date())
  var revision = 0
  @ObservationIgnored private var membership: [String: Set<String>] = [:]
  @ObservationIgnored private var likedIDs: Set<String>?
  func contains(_ song: Song, in list: Playlist) -> Bool {
    _ = data.lists
    _ = downloads.records
    if let ids = membership[list.id] { return ids.contains(song.id) }
    let songs = data.tracks(in: list, downloads: list.rule == nil ? [] : downloads.saved)
    let ids = Set(songs.map(\.id))
    membership[list.id] = ids
    return ids.contains(song.id)
  }
  func invalidateMembership() { membership.removeAll() }
  func releaseIndexes() {
    invalidateMembership()
    likedIDs = nil
    discovery.fullCharts.removeAll()
  }

  func closePresentation() {
    searchFocus.dismiss()
    guide.clearTip()
    dragged.removeAll()
    listeningPanel = nil
    restTask?.cancel()
    restTask = nil
    controlsIdle = false
  }

  func clearWindowPosition() {
    windowList = nil
    windowOffset = nil
    windowJournal = nil
    windowQuery = nil
  }
  var selectedSongs = [Song]()
  @ObservationIgnored var positions = [Page: ListPosition]()
  @ObservationIgnored var windowJournal: (tab: JournalTab, date: Date, day: Int?)?
  @ObservationIgnored var windowQuery: String?
  @ObservationIgnored var windowList: WindowList?
  @ObservationIgnored var windowOffset: (page: Page, y: CGFloat)?
  @ObservationIgnored var queueOffset: (history: Bool, anchor: TrackSelection?)?
  private func positionKey(_ page: Page) -> String? {
    switch page {
    case .list(let id): return "list-" + id
    case .shelf(let shelf): return shelf.id
    case .local, .likes, .recent, .downloads, .duplicates, .missing, .queue: return page.title
    case .works(let artist, let album): return "works-" + artist + "\n" + album
    default: return nil
    }
  }
  func lastPosition(_ page: Page) -> ListPosition? {
    if let pos = positions[page] { return pos }
    guard let key = positionKey(page), let bytes = searchDefaults?.data(forKey: "position-" + key)
    else { return nil }
    return try? JSONDecoder().decode(ListPosition.self, from: bytes)
  }
  func storePosition(_ pos: ListPosition?, on page: Page) {
    positions[page] = pos
    guard let key = positionKey(page) else { return }
    searchDefaults?.set(pos.flatMap { try? JSONEncoder().encode($0) }, forKey: "position-" + key)
  }
  private let searchDefaults: UserDefaults?
  static let searchHistoryLimit = 12
  private(set) var history = [String]() {
    didSet { searchDefaults?.set(history, forKey: "searchHistory") }
  }
  var rememberSearch = false {
    didSet {
      if !rememberSearch { clearSearchHistory() }
      searchDefaults?.set(rememberSearch, forKey: "rememberSearch")
    }
  }
  private static func recentTerms(_ terms: [String]) -> [String] {
    var seen = Set<String>()
    var result = [String]()
    for term in terms {
      let text = term.trimmingCharacters(in: .whitespacesAndNewlines)
      if !text.isEmpty && seen.insert(Recording.key(text)).inserted { result.append(text) }
      if result.count == searchHistoryLimit { break }
    }
    return result
  }

  func recentSearches(matching term: String) -> [String] {
    guard rememberSearch else { return [] }
    let key = Recording.key(term)
    guard !key.isEmpty else { return history }
    return history.filter { LocalMatch.matches(Recording.key($0), term: key) }
  }

  func removeSearch(_ term: String) { history.removeAll { $0 == term } }
  func clearSearchHistory() { history = [] }

  var query = ""
  var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
  var provider: Provider = .audius {
    didSet { searchDefaults?.set(provider.rawValue, forKey: "catalog") }
  }
  var browseSource: ShelfSource {
    get { discovery.source }
    set {
      discovery.select(newValue)
      searchDefaults?.set(newValue.rawValue, forKey: "shelfSource")
    }
  }
  var matchCatalogs = UserDefaults.standard.object(forKey: "matchCatalogs") as? Bool ?? true {
    didSet { UserDefaults.standard.set(matchCatalogs, forKey: "matchCatalogs") }
  }
  var fallbackIDs = [String]() {
    didSet { searchDefaults?.set(fallbackIDs, forKey: "fallbackIDs") }
  }
  var sourceStatus = [String: String]() {
    didSet { searchDefaults?.set(sourceStatus, forKey: "sourceHealth") }
  }
  var successes = [String: Date]() {
    didSet { searchDefaults?.set(successes, forKey: "sourcePlayed") }
  }
  var capabilities = [String: String]() {
    didSet { searchDefaults?.set(capabilities, forKey: "sourceCapabilities") }
  }
  var attempts = [PlaybackAttempt]()
  func report(_ name: String, _ stage: String, _ result: String) {
    attempts.insert(PlaybackAttempt(name: name, stage: stage, result: result), at: 0)
    if attempts.count > 40 { attempts.removeLast() }
  }
  func health(_ id: String) -> String {
    let when =
      successes[id].map { " · 上次成功 " + $0.formatted(date: .abbreviated, time: .shortened) } ?? ""
    return (sourceStatus[id] ?? "尚未验证") + when + (capabilities[id] ?? "")
  }
  private var selectedFallbacks: [Script] {
    var seen = Set<String>()
    return fallbackIDs.compactMap { id in
      guard seen.insert(id).inserted else { return nil }
      return scripts.first { $0.id == id }
    }
  }

  /// Snapshot the configured order. Recheck consent before using each script.
  func fallbackSources(after primary: Script) -> [Script] {
    selectedFallbacks.filter { $0.id != primary.id }
  }

  func moveFallback(_ id: String, _ move: FallbackMove) {
    guard let primary = active else { return }
    var order = selectedFallbacks.map(\.id)
    // A previous backup can temporarily be the primary. Keep its saved slot.
    let hidden = order.firstIndex(of: primary.id)
    if let hidden { order.remove(at: hidden) }
    guard let index = order.firstIndex(of: id),
      let target = move.destination(from: index, count: order.count)
    else { return }
    order.remove(at: index)
    order.insert(id, at: target)
    if let hidden { order.insert(primary.id, at: hidden) }
    fallbackIDs = order
  }

  func allows(_ script: Script, primary: Script) -> Bool {
    activeID == primary.id && active?.script.utf8.elementsEqual(primary.script.utf8) == true
      && !AppNetwork.shared.offline
      && (script.id == primary.id || fallbackIDs.contains(script.id))
      && scripts.contains { $0.id == script.id && $0.script.utf8.elementsEqual(script.script.utf8) }
  }
  var aliasSong: Song?
  var aliasName = ""
  let guide: Guide
  var showSources: Bool {
    get { guide.presented && [.manager, .required, .setup].contains(guide.page) }
    set {
      if newValue { guide.open(.manager) }
      else if showSources { guide.close() }
    }
  }
  var showCreate = false
  var ruleDraft: Playlist?
  var creatingWith = [Song]()
  func beginPlaylist(_ songs: [Song] = []) {
    var ids = Set<String>()
    creatingWith = songs.filter { ids.insert($0.id).inserted }
    showCreate = true
  }
  var notice: String?
  var importing = false
  var scripts = [Script]()
  var activeID: String = UserDefaults.standard.string(forKey: "source") ?? "" {
    didSet { searchDefaults?.set(activeID, forKey: "source") }
  }
  var active: Script? { scripts.first { $0.id == activeID } }
  var quality = UserDefaults.standard.string(forKey: "quality") ?? "320k" {
    didSet { UserDefaults.standard.set(quality, forKey: "quality") }
  }
  private let file: URL
  private let scriptsFile: URL
  private let writer = DispatchQueue(label: "Miyuvo.save", qos: .utility)
  private var canSave = true
  private struct Edit {
    var lists: [Playlist]?
    var likes: [Song]?
    var local: [Song]?
    var recent: [Song]?
    var sort: (Page, TrackOrder)?
    var label: String {
      sort != nil
        ? "排序" : lists != nil ? "歌单更改" : likes != nil ? "喜欢更改" : recent != nil ? "最近播放更改" : "本地曲目更改"
    }
  }
  private var undoStack = [Edit]()
  private var redoStack = [Edit]()
  @ObservationIgnored private var applying = false
  var undoLabel: String? { undoStack.last?.label }
  var redoLabel: String? { redoStack.last?.label }
  var sortChange: (page: Page, value: TrackOrder, token: UUID)?
  @ObservationIgnored var sorts = [Page: TrackOrder]()
  private func remember(_ edit: Edit) {
    undoStack.append(edit)
    if undoStack.count > 20 { undoStack.removeFirst() }
    redoStack = []
  }
  func sort(_ page: Page, from: TrackOrder, to: TrackOrder) {
    guard from != to else { return }
    sorts[page] = to
    remember(Edit(sort: (page, from)))
  }
  func restoreLists(redo: Bool = false) {
    guard let edit = redo ? redoStack.popLast() : undoStack.popLast() else { return }
    applying = true
    defer { applying = false }
    var inverse = Edit()
    var copy = data
    if let lists = edit.lists {
      inverse.lists = copy.lists
      copy.lists = lists
    }
    if let likes = edit.likes {
      inverse.likes = copy.likes
      copy.likes = likes
    }
    if let local = edit.local {
      inverse.local = copy.local
      copy.local = local
    }
    if let recent = edit.recent {
      inverse.recent = copy.recent
      copy.recent = CollectionData.recentTracks(recent)
    }
    if let (target, value) = edit.sort {
      inverse.sort = (target, sorts[target] ?? TrackOrder())
      sorts[target] = value
      if var pos = lastPosition(target) {
        pos.order = value
        storePosition(pos, on: target)
      }
      sortChange = (target, value, UUID())
    } else {
      data = copy
    }
    if redo { undoStack.append(inverse) } else { redoStack.append(inverse) }
    if !valid(page) { go(.likes) }
  }
  var data: CollectionData {
    didSet {
      if oldValue.likes != data.likes { likedIDs = nil }
      if oldValue.lists != data.lists {
        invalidateMembership()
      } else {
        for list in data.lists where list.rule != nil { membership[list.id] = nil }
      }
      revision &+= 1
      if !applying {
        var edit = Edit()
        if oldValue.lists != data.lists { edit.lists = oldValue.lists }
        if oldValue.likes != data.likes { edit.likes = oldValue.likes }
        if oldValue.local != data.local { edit.local = oldValue.local }
        if oldValue.recent != data.recent { edit.recent = oldValue.recent }
        if edit.lists != nil || edit.likes != nil || edit.local != nil || edit.recent != nil {
          remember(edit)
        }
      }
      save()
    }
  }
  static func migrate(from old: URL, to root: URL) throws {
    let fm = FileManager.default
    guard
      fm.fileExists(atPath: old.appending(path: "Library.json").path)
        || fm.fileExists(atPath: old.appending(path: "Sources.json").path),
      !fm.fileExists(atPath: root.path)
    else { return }
    let staging = root.deletingLastPathComponent().appending(path: ".Miyuvo-\(UUID().uuidString)")
    try fm.createDirectory(at: staging, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: staging) }
    for file in ["Library.json", "Sources.json"] {
      let item = old.appending(path: file)
      if fm.fileExists(atPath: item.path) {
        try fm.copyItem(at: item, to: staging.appending(path: file))
      }
    }
    try fm.moveItem(at: staging, to: root)
    let defaults = UserDefaults.standard
    if let values = defaults.persistentDomain(forName: "org.sonora-player.mac") {
      for key in ["catalog", "source", "quality", "volume", "showAlbums"]
      where defaults.object(forKey: key) == nil {
        if let value = values[key] { defaults.set(value, forKey: key) }
      }
    }
  }
  init(root: URL = LocalFiles.root, searchDefaults defaults: UserDefaults? = nil) {
    searchDefaults = defaults ?? (root == LocalFiles.root ? .standard : nil)
    guide = Guide(defaults: searchDefaults)
    downloads = Downloads(root: root)
    sourceStatus = searchDefaults?.dictionary(forKey: "sourceHealth") as? [String: String] ?? [:]
    successes = searchDefaults?.dictionary(forKey: "sourcePlayed") as? [String: Date] ?? [:]
    capabilities =
      searchDefaults?.dictionary(forKey: "sourceCapabilities") as? [String: String] ?? [:]
    fallbackIDs = searchDefaults?.stringArray(forKey: "fallbackIDs") ?? []
    file = root.appending(path: "Library.json")
    scriptsFile = root.appending(path: "Sources.json")
    data = CollectionData()
    rememberSearch = searchDefaults?.bool(forKey: "rememberSearch") ?? false
    if rememberSearch {
      history = Self.recentTerms(searchDefaults?.stringArray(forKey: "searchHistory") ?? [])
    }
    provider = Provider(rawValue: searchDefaults?.string(forKey: "catalog") ?? "") ?? .audius
    do {
      if root == LocalFiles.root {
        try Self.migrate(from: URL.applicationSupportDirectory.appending(path: "Sonora"), to: root)
        activeID = UserDefaults.standard.string(forKey: "source") ?? ""
        quality = UserDefaults.standard.string(forKey: "quality") ?? "320k"
      }
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      if FileManager.default.fileExists(atPath: file.path) {
        var saved = try JSONDecoder().decode(CollectionData.self, from: Data(contentsOf: file))
        let retained = CollectionData.recentTracks(saved.recent)
        let trimmed = retained.count != saved.recent.count
        if trimmed { saved.recent = retained }
        data = saved
        if trimmed { save() }
      }
    } catch {
      canSave = false
      notice = "资料库读取失败，本次修改不会覆盖原文件。" + error.localizedDescription
    }
    undoStack = []
    redoStack = []
    if let bytes = try? Data(contentsOf: scriptsFile) {
      scripts = (try? JSONDecoder().decode([Script].self, from: bytes)) ?? []
    }
    downloads.library = self
    let saved = searchDefaults?.string(forKey: "shelfSource").flatMap(
      ShelfSource.init(rawValue:))
    discovery.select(saved ?? (active == nil ? .audius : .wy))
    discovery.configure(searchDefaults)
  }
  @ObservationIgnored private var queuedWrite: DispatchWorkItem?
  private func save() {
    guard canSave else { return }
    queuedWrite?.cancel()
    let write = DispatchWorkItem { [file, data, weak self] in
      do { try JSONEncoder().encode(data).write(to: file, options: .atomic) } catch {
        DispatchQueue.main.async { self?.notice = "资料库保存失败。" + error.localizedDescription }
      }
    }
    queuedWrite = write
    writer.async(execute: write)
  }
  var root: URL { file.deletingLastPathComponent() }
  var snapshots: URL { root.appending(path: "Snapshots") }
  func snapshot() throws {
    guard canSave else { throw Problem("当前资料库不可写。") }
    let fm = FileManager.default
    try fm.createDirectory(at: snapshots, withIntermediateDirectories: true)
    let path = snapshots.appending(
      path: "Miyuvo-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(5)).json")
    try LibraryArchive(collection: data).write(path)
  }
  func restore(_ archive: LibraryArchive, replace: Bool) throws {
    flush()
    try snapshot()
    var updated = replace ? archive.collection : archive.merging(into: data)
    updated.recent = CollectionData.recentTracks(updated.recent)
    try JSONEncoder().encode(updated).write(to: file, options: .atomic)
    data = updated
    undoStack = []
    redoStack = []
    sorts = [:]
    positions.removeAll()
    if !valid(page) { go(.likes) }
  }
  func flush() {
    writer.sync {}
    queuedWrite = nil
  }
  private var sessionFile: URL { file.deletingLastPathComponent().appending(path: "Queue.json") }
  func restoreSession() -> PlaybackSession? {
    guard canSave, let data = try? Data(contentsOf: sessionFile),
      let session = try? JSONDecoder().decode(PlaybackSession.self, from: data),
      session.valid
    else { return nil }
    return session
  }
  func saveSession(_ session: PlaybackSession?) {
    guard canSave else { return }
    do {
      if let session {
        try JSONEncoder().encode(session).write(to: sessionFile, options: .atomic)
      } else if FileManager.default.fileExists(atPath: sessionFile.path) {
        try FileManager.default.removeItem(at: sessionFile)
      }
    } catch {
      notice = "无法保存播放队列。" + error.localizedDescription
    }
  }
  func go(_ dest: Page) {
    if listening { listening = false }
    guard dest != page else { return }
    if valid(page) { past.append(page) }
    if past.count > 50 { past.removeFirst() }
    if !future.isEmpty { future.removeAll() }
    show(dest)
  }
  @ObservationIgnored private var finderURLs = [URL]()
  @ObservationIgnored private var finderTask: Task<Void, Never>?
  func openFile(_ url: URL, player: Player) {
    guard url.isFileURL else { return }
    finderURLs.append(url)
    finderTask?.cancel()
    finderTask = Task { [weak self, weak player] in
      try? await Task.sleep(for: .milliseconds(120))
      guard !Task.isCancelled, let self, let player else { return }
      let files = self.finderURLs
      self.finderURLs = []
      self.load(files, playWith: player)
    }
  }
  func openLink(_ url: URL) {
    if url.isFileURL {
      load([url])
      return
    }
    guard url.scheme == "miyuvo", url.user == nil, url.password == nil, url.port == nil else {
      return
    }
    switch url.host {
    case "show":
      if let target = [
        "/downloads": Page.downloads, "/likes": .likes, "/queue": .queue, "/local": .local,
      ][url.path] {
        go(target)
      }
    case "search":
      guard
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: {
          $0.name == "q"
        })?.value?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty, q.count <= 120
      else { return }
      listening = false
      query = q
      focusSearch()
    default: break
    }
  }
  func search() {
    let text = searchTerm
    if !text.isEmpty {
      if rememberSearch { history = Self.recentTerms([text] + history) }
      go(.search(text, AppNetwork.shared.offline ? .library : provider))
      if searchDefaults?.bool(forKey: "clearSearch") == true { query = "" }
    }
  }
  func like(_ song: Song) {
    if liked(song) {
      data.likes.removeAll { $0.id == song.id }
    } else {
      data.likes.insert(song, at: 0)
    }
  }
  func liked(_ song: Song) -> Bool {
    _ = data.likes
    if likedIDs == nil { likedIDs = Set(data.likes.map(\.id)) }
    return likedIDs?.contains(song.id) == true
  }
  func record(_ song: Song, newPlay: Bool = true, playlistID: String? = nil) {
    var copy = data
    copy.recent = CollectionData.recentTracks(copy.recent, playing: song)
    copy.last = song
    if newPlay {
      copy.countPlay(song)
      if !song.live && (searchDefaults?.object(forKey: "keepJournal") as? Bool) != false {
        if copy.listens == nil { copy.listens = [] }
        copy.listens?.append(Listen(song: song, playlistID: playlistID))
        if let count = copy.listens?.count, count > 10000 {
          copy.listens?.removeFirst(count - 10000)
        }
      }
    }
    // A newly played track must survive undoing an earlier history edit.
    for i in undoStack.indices where undoStack[i].recent != nil {
      undoStack[i].recent = CollectionData.recentTracks(undoStack[i].recent ?? [], playing: song)
    }
    for i in redoStack.indices where redoStack[i].recent != nil {
      redoStack[i].recent = CollectionData.recentTracks(redoStack[i].recent ?? [], playing: song)
    }
    applying = true
    data = copy
    applying = false
  }
  func markSkipped(_ song: Song) {
    guard !song.live, (searchDefaults?.object(forKey: "keepJournal") as? Bool) != false else {
      return
    }
    var count = data.skipped ?? [:]
    if count.count > 10000 { count.removeAll() }
    count[song.id] = min(10, max(0, count[song.id] ?? 0)) + 1
    data.skipped = count
  }
  func create(_ name: String) {
    let list = Playlist(name: name, songs: creatingWith)
    data.lists.append(list)
    creatingWith = []
    go(.list(list.id))
  }
  func add(_ song: Song, to list: Playlist) {
    guard let index = data.lists.firstIndex(where: { $0.id == list.id && $0.rule == nil }),
      !data.lists[index].songs.contains(where: { $0.id == song.id })
    else { return }
    if UserDefaults.standard.bool(forKey: "addToStart") {
      data.lists[index].songs.insert(song, at: 0)
    } else {
      data.lists[index].songs.append(song)
    }
  }
  func chooseFiles() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = true
    panel.allowedContentTypes = [.audio, .mpeg4Movie]
    panel.prompt = "导入音乐"
    if panel.runModal() == .OK { load(panel.urls) }
  }
  @ObservationIgnored private var waitingFiles = [(urls: [URL], player: Player?)]()
  func load(_ urls: [URL], playWith player: Player? = nil) {
    if importing {
      waitingFiles.append((urls, player))
      return
    }
    importing = true
    go(.local)
    Task {
      defer {
        importing = false
        if !waitingFiles.isEmpty {
          let next = waitingFiles.removeFirst()
          load(next.urls, playWith: next.player)
        }
      }
      let songs = await LocalFiles.scan(urls)
      guard !songs.isEmpty else {
        notice = "没有找到可播放的本地音频。"
        return
      }
      let old = Dictionary(
        data.local.compactMap { song in song.url.map { ($0, song.id) } },
        uniquingKeysWith: { a, _ in a })
      let imported = songs.map { song in
        var copy = song
        copy.id = old[song.url ?? root] ?? song.id
        return copy
      }
      let ids = Set(imported.map(\.id))
      data.local = data.local.filter { !ids.contains($0.id) } + imported
      player?.play(imported)
    }
  }
  func importLX() async throws -> Int {
    var imported = false
    defer { if !Task.isCancelled { UsageCounts.shared.use(.import, success: imported) } }
    let lists = try await Task.detached { try LX.lists() }.value
    guard let first = lists.first else { throw Problem("没有找到可导入的 LX 歌单。") }
    try Task.checkCancellation()
    data.merge(lists)
    imported = true
    if showSources || (guide.presented && guide.page == .migration) { guide.close() }
    go(.list(first.id))
    return lists.count
  }
  // Number identical names in import order, independent of fallback priority.
  func sourceLabel(_ source: Script) -> String {
    let matches = scripts.filter { $0.name == source.name }
    guard matches.count > 1, let index = matches.firstIndex(where: { $0.id == source.id })
    else { return source.name }
    return "\(source.name)（\(index + 1)）"
  }

  func removeSource(_ source: Script) throws {
    guard let index = scripts.firstIndex(where: { $0.id == source.id }),
      scripts[index] == source, scripts[index].script.utf8.elementsEqual(source.script.utf8)
    else { throw Problem("音源已更改，请重新选择要移除的音源。") }
    var remaining = scripts
    remaining.remove(at: index)
    try changeScripts(remaining)
  }

  func changeScripts(_ new: [Script]) throws {
    let bytes = try JSONEncoder().encode(new)
    let staged = root.appending(path: ".sources-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: staged) }
    guard
      FileManager.default.createFile(
        atPath: staged.path, contents: bytes, attributes: [.posixPermissions: 0o600]),
      rename(staged.path, scriptsFile.path) == 0
    else {
      throw Problem("保存失败，请检查资料库是否可写。")
    }
    let previous = active
    let kept = Set(
      new.filter { s in
        scripts.contains { $0.id == s.id && $0.script.utf8.elementsEqual(s.script.utf8) }
      }.map(\.id))
    fallbackIDs = fallbackIDs.filter(kept.contains)
    sourceStatus = sourceStatus.filter { kept.contains($0.key) }
    successes = successes.filter { kept.contains($0.key) }
    capabilities = capabilities.filter { kept.contains($0.key) }
    scripts = new
    if previous == nil || !kept.contains(activeID) { activeID = "" }
  }
  @discardableResult
  func mergeSources(_ incoming: [Script], replacing target: Script? = nil) throws -> SourceMerge {
    if let target {
      guard scripts.contains(target), incoming.count == 1, incoming.first?.id == target.id
      else { throw Problem("音源已更改，请重新打开来源详情。") }
    }
    let merge = try SourceMerge(existing: scripts, incoming: incoming)
    if merge.added + merge.updated > 0 { try changeScripts(merge.result) }
    return merge
  }
  func importSourceBatch(from url: URL?) throws -> SourceMerge {
    try mergeSources(LX.sources(at: url ?? LX.sourceFile))
  }

  func importSources(from url: URL? = nil) throws -> Int {
    let merge = try importSourceBatch(from: url)
    return merge.added + merge.updated
  }
}
