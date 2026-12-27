import AppKit
import ImageIO
import SwiftUI

@main enum Entry {
  @MainActor static func main() {
    MiyuvoApp.main()
  }
}

@MainActor final class Lifecycle: NSObject, NSApplicationDelegate {
  weak var player: Player?
  let statusMenu = StatusMenu()
  private var pressure: DispatchSourceMemoryPressure?

  func monitorMemory() {
    guard pressure == nil else { return }
    let events = DispatchSource.makeMemoryPressureSource(
      eventMask: [.normal, .warning, .critical], queue: .main)
    pressure = events
    events.setEventHandler { [weak self] in
      guard let self, let event = self.pressure?.data else { return }
      let stressed = !event.intersection([.warning, .critical]).isEmpty
      Cover.setPressure(stressed)
      if stressed {
        WaterRenderer.discardCache()
        self.player?.library.releaseIndexes()
        self.player?.releaseClosedWindow()
        if event.contains(.critical) { self.player?.hibernateAudio() }
      }
    }
    events.resume()
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    UsageCounts.shared.recordActivation()
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func applicationWillTerminate(_ notification: Notification) {
    pressure?.cancel()
    statusMenu.stop()
    player?.shutdown()
  }
}

@MainActor struct MiyuvoApp: App {
  @NSApplicationDelegateAdaptor(Lifecycle.self) private var lifecycle
  @AppStorage("appearance") private var appearance = Appearance.system
  @AppStorage("showStatusPlayer") private var showStatusPlayer = true
  @State private var launched = false
  @State private var updates = Updates()
  @State private var library: Library
  @State private var player: Player
  init() {
    #if DEBUG
      let preview = ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] != nil
      let lib =
        preview
        ? Library(
          root: FileManager.default.temporaryDirectory.appending(
            path: "MiyuvoPreview-" + UUID().uuidString),
          searchDefaults: ProcessInfo.processInfo.environment["MIYUVO_GUIDE"] == nil ? nil : .standard)
        : Library()
      if preview {
        let env = ProcessInfo.processInfo.environment
        if env["MIYUVO_SCENARIO"] == "guide-test" {
          lib.scripts = [Script(id: "fixture", name: "测试音源", script: """
            lx.on('request', () => 'https://example.invalid/demo');
            lx.send('inited', {sources:{wy:{actions:['musicUrl']}}});
            """)]
        }
        if env["MIYUVO_FIXTURE"] == "1" {
          var track = Catalog.stations[0]
          track.source = "local"
          track.name = "Morning Light"
          track.artist = "Miyuvo"
          track.duration = 250
          track.url = nil
          lib.data.last = track
          lib.data.recent = Array(Catalog.stations.prefix(6))
        }
        lib.discovery.select(
          ShelfSource.allCases.first {
            $0.key == env["MIYUVO_CATALOG"] || $0.rawValue == env["MIYUVO_CATALOG"]
          } ?? .wy)
        if env["MIYUVO_PAGE"]?.hasPrefix("set-") == true { lib.go(.local) }
        switch env["MIYUVO_PAGE"] {
        case "recent", "queue", "listening", "playlist", "tracks", "instrumental", "sources",
          "timed", "journal":
          if env["MIYUVO_FIXTURE"] == "1" {
            lib.data.recent = [
              ("雾里", "南屿", "白昼漫游", "mist", 216),
              ("A Little Blue", "The Noras", "Late Sessions", "jazz", 259),
              ("Morning Light", "Miyuvo", "Still Water", "pool", 250),
              ("月亮与潮汐", "林溪", "夜航", "moon", 301),
              ("Interlude", "Noah Ellis", "Paper Keys", "piano", 134),
              ("日落之前", "岛屿来信", "海岸线", "sunset", 233),
            ].map { name, artist, album, art, duration in
              Song(
                id: art, name: name, artist: artist, album: album, art: art,
                duration: Double(duration), url: nil, source: "local")
            }
            lib.data.last = lib.data.recent[2]
          }
          lib.go(env["MIYUVO_PAGE"] == "queue" ? .queue : .recent)
          if env["MIYUVO_PAGE"] == "journal" {
            let now = Date()
            let songs = lib.data.recent
            lib.data.listens = [17, 15, 14, 10, 9, 6, 4, 3, 1, 0].flatMap { offset -> [Listen] in
              guard let date = Calendar.current.date(byAdding: .day, value: -offset, to: now),
                songs.count >= 6
              else { return [] }
              return [1, 3, 5, 0, 2, 5].enumerated().map { i, index in
                Listen(date: date.addingTimeInterval(Double(i - 5) * 300), song: songs[index])
              }
            }
            lib.go(.memories)
          }
          if env["MIYUVO_PAGE"] == "instrumental" {
            lib.data.last?.name = "The Eternal Vow"
            lib.data.last?.artist = "National Cinema Symphony Orchestra"
            lib.data.last?.album = "China: A Romantic Journey"
            lib.data.last?.art = "sunset"
          }
          if env["MIYUVO_PAGE"] == "tracks" {
            for i in lib.data.recent.indices {
              lib.data.recent[i].source = "wy"
              lib.data.recent[i].meta = "{}"
            }
            lib.data.last = lib.data.recent[2]
            lib.data.playCounts = ["mist": 12, "jazz": 3, "pool": 28, "moon": 1, "sunset": 5]
          }
          if env["MIYUVO_PAGE"] == "playlist" || env["MIYUVO_PAGE"] == "tracks" {
            let list = Playlist(name: "白昼漫游", songs: lib.data.recent)
            lib.data.lists = [list, Playlist(name: "长篇曲目", rule: SmartRule(minimum: 4))]
            lib.go(.list(list.id))
          }
        case "aggregate": lib.go(.search("晴天", .all))
        case "personal":
          lib.data.recent = lib.data.recent.map { song in
            var copy = song
            copy.source = "local"
            return copy
          }
          lib.data.likes = lib.data.recent + [lib.data.last].compactMap { $0 }
        case "groups": lib.go(.directories(true))
        case "panel":
          lib.go(.recent)
          lib.queuePanel = true
        case "likes": lib.go(.likes)
        case "downloads": lib.go(.downloads)
        case "local": lib.go(.local)
        case "browse": lib.go(.browse)
        case "charts": lib.go(.charts)
        case "shelf":
          if let file = env["MIYUVO_PREVIEW_SHELVES"],
            let data = try? Data(contentsOf: URL(fileURLWithPath: file)),
            let first = try? Catalog.shelves(data, source: lib.discovery.source).first
          {
            lib.go(.shelf(first))
          } else {
            lib.go(.shelf(Shelf.highlights(lib.discovery.source)[0]))
          }
        default: break
        }
      }
    #else
      let lib = Library()
    #endif
    _library = State(initialValue: lib)
    #if DEBUG
      let player = Player(lib, system: !preview)
      if preview, ProcessInfo.processInfo.environment["MIYUVO_PREVIEW_EQ"] == "1" {
        player.sound.transition = .fade
        player.sound.equalize = true
        player.sound.bands = [-2, 0, 3, 2, 0]
      }
      if preview, lib.page == .queue || lib.queuePanel, lib.data.recent.count == 6 {
        player.queue = lib.data.recent
        player.index = 2
        player.prioritize(5)
        player.prioritize(5)
        player.seek(83)
      }
      if preview {
        let fixture = ProcessInfo.processInfo.environment["MIYUVO_SCENARIO"]
        switch fixture {
        case "broken":
          let records = lib.data.recent.map { song in
            OfflineTrack(
              song: song, file: lib.root.appending(path: song.id + ".mp3"), bytes: 4_000_000)
          }
          try? lib.downloads.persist(records)
          lib.go(.downloads)
        case "albums", "local-albums":
          lib.data.local = lib.data.recent
          for i in lib.data.local.indices.prefix(2) { lib.data.local[i].album = "夜航" }
          if fixture == "albums" {
            lib.go(.directories(true))
          } else {
            UserDefaults.standard.set(true, forKey: "showAlbums")
            lib.go(.local)
          }
        case "queue", "queue-failure":
          player.queue = lib.data.recent
        default: break
        }
      }
      _player = State(initialValue: player)
    #else
      _player = State(initialValue: Player(lib))
    #endif
  }
  var body: some Scene {
    Window("Miyuvo", id: "main") {
      GeometryReader { geometry in Shell(width: geometry.size.width) }
        #if DEBUG
          .overlay {
            if ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] != nil,
              ProcessInfo.processInfo.environment["MIYUVO_PAGE"]?.hasPrefix("set-") == true
            {
              Preferences().environment(updates).background(
                Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 18)
              ).compositingGroup().shadow(radius: 15)
            }
          }
        #endif
        .modifier(GuidePresentation())
        .task(id: library.guide.presented) {
          guard !library.guide.presented else { return }
          do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
          guard !library.guide.presented else { return }
          UsageCounts.shared.ask()
        }
        .environment(library).environment(player)
        .background { MainWindowClose(player: player).frame(width: 0, height: 0) }
        .modifier(StatusMenuActions(lifecycle: lifecycle))
        .onChange(of: AppNetwork.shared.offline, initial: true) { _, offline in
          if offline || NSApp.isActive { UsageCounts.shared.recordActivation() }
          if offline {
            if !library.downloads.jobs.isEmpty { library.downloads.pauseAll() }
            player.enterOffline()
          }
        }
        .onChange(of: AppNetwork.shared.route) { _, _ in library.discovery.clear() }
        .onOpenURL { url in
          if library.guide.page == .welcome { library.guide.close() }
          if url.isFileURL {
            library.openFile(url, player: player)
          } else {
            library.openLink(url)
          }
        }
        .preferredColorScheme(appearance.scheme)
        #if DEBUG
          .preferredColorScheme(
            ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] == nil
              ? nil
              : (ProcessInfo.processInfo.environment["MIYUVO_THEME"] == "light" ? .light : .dark))
        #endif
        .frame(minWidth: 890, minHeight: 558)
        .onAppear {
          player.setMainWindowClosed(false)
          lifecycle.monitorMemory()
          lifecycle.player = player
          #if DEBUG
            if ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] != nil {
              if let name = ProcessInfo.processInfo.environment["MIYUVO_GUIDE"] {
                if name == "first" {
                  library.prepareGuide()
                } else if let page = GuidePage(rawValue: name) {
                  library.guide.open(page, requested: page == .required ? player.current : nil)
                }
              }
              return
            }
          #endif
          guard !launched else { return }
          launched = true
          library.prepareGuide()
          updates.schedule()
          if !library.guide.presented, UserDefaults.standard.bool(forKey: "searchOnLaunch") {
            DispatchQueue.main.async { library.focusSearch() }
          }
        }
    }
    .windowToolbarStyle(.unified(showsTitle: false))
    .defaultSize(width: 1180, height: 815)
    .commands {
      GuideCommands(library: library) { lifecycle.statusMenu.openMain?() }
      CommandGroup(after: .appInfo) {
        UpdateMenuItem(available: updates.pending != nil)
      }
      CommandGroup(after: .undoRedo) {
        Button("撤销" + (library.undoLabel ?? "资料库编辑")) { library.restoreLists() }.disabled(
          library.undoLabel == nil)
        Button("重做" + (library.redoLabel ?? "资料库编辑")) { library.restoreLists(redo: true) }.disabled(
          library.redoLabel == nil)
        Divider()
        Button("复制歌曲信息") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(
            library.selectedSongs.map { $0.name + " — " + $0.artist }.joined(separator: "\n"),
            forType: .string)
        }.disabled(library.selectedSongs.isEmpty)
        Button("将所选歌曲加入队尾") {
          player.queueSelection(
            library.selectedSongs, next: false, fromDownloads: library.page.requiresSavedFile)
        }.disabled(
          library.selectedSongs.isEmpty
            || (library.page.requiresSavedFile
              && library.downloads.playable(library.selectedSongs).isEmpty)
        )
        Button("用所选歌曲新建歌单…") { library.beginPlaylist(library.selectedSongs) }.disabled(
          library.selectedSongs.isEmpty)
      }
      CommandGroup(replacing: .newItem) {
        Button("导入音乐…") { library.chooseFiles() }.keyboardShortcut("o")
        Button("收藏当前时刻") {
          if let song = player.current { library.bookmark(song, time: player.progress.elapsed) }
        }.keyboardShortcut("b").disabled(player.current?.live != false)
        Menu("导出当前歌词") {
          ForEach(LyricExport.Format.allCases, id: \.self) { format in
            Button(format.title + "…") { player.exportLyrics(format) }
          }
        }.disabled(player.current == nil || !player.hasLyrics)
        Button("新建歌单…") {
          library.beginPlaylist()
        }.keyboardShortcut("n")
        Button("新建智能歌单…") { library.ruleDraft = Playlist(name: "", rule: SmartRule()) }
          .keyboardShortcut("n", modifiers: [.command, .option])
        Button("播放音源与导入…") { library.showSources = true }.keyboardShortcut(
          ",", modifiers: [.command, .shift])
      }
      CommandMenu("前往") {
        Button("搜索…") {
          if let field = library.searchFocus.settings, let window = field.window, window.isKeyWindow
          {
            window.makeFirstResponder(field)
            field.selectText(nil)
          } else {
            library.focusSearch()
          }
        }.keyboardShortcut("f")
        Divider()
        Button("返回") { library.back() }.keyboardShortcut("[").disabled(!library.canGoBack)
        Button("前进") { library.forward() }.keyboardShortcut("]").disabled(!library.hasFuture)
        Divider()
        Button("主页") { library.go(.discover) }.keyboardShortcut("1")
        Button("歌单广场") { library.go(.browse) }.keyboardShortcut("2")
        Button("排行榜") { library.go(.charts) }.keyboardShortcut("3")
        Button("已下载") { library.go(.downloads) }.keyboardShortcut("5")
        Button(library.queueAction) { library.toggleQueue() }.keyboardShortcut("4")
      }
      CommandMenu("播放") {
        Toggle(
          "离线播放",
          isOn: Binding(get: { AppNetwork.shared.offline }, set: { AppNetwork.shared.offline = $0 })
        )
        Button(library.listening ? "收起正在播放" : "展开正在播放") {
          if library.listening { library.cancelListening() } else { library.listening = true }
        }.keyboardShortcut(.return, modifiers: .command).disabled(
          player.current == nil || library.searchFocus.active != nil)
        Button("恢复上一个队列") { player.restorePrevious() }.disabled(player.previousQueue == nil)
        Button("仅保留当前歌曲") { player.onlyCurrent() }.disabled(player.queue.count < 2)
        Button(player.panels.miniVisible ? "关闭迷你播放器" : "迷你播放器") { player.panels.toggleMini(player) }
          .keyboardShortcut("m", modifiers: [.command, .shift])
        Button(player.panels.lyricsVisible ? "隐藏桌面歌词" : "显示桌面歌词") {
          player.panels.toggleLyrics(player)
        }.keyboardShortcut("l", modifiers: [.command, .shift])
        Divider()
        Button(player.words.locked ? "解锁桌面歌词" : "锁定桌面歌词") { player.words.locked.toggle() }
        Button(player.playAction) { player.toggle() }
          .keyboardShortcut("p").disabled(player.current == nil)
        Button("上一首") { player.previous() }.disabled(!player.canSkip).keyboardShortcut(.leftArrow)
        Button("下一首") { player.next() }.disabled(!player.canSkip).keyboardShortcut(.rightArrow)
        Divider()
        Button("后退 10 秒") { player.skip(.backward) }
          .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
          .disabled(!player.canSeek)
        Button("前进 10 秒") { player.skip(.forward) }
          .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
          .disabled(!player.canSeek)
      }
    }
    MenuBarExtra(
      isInserted: Binding(
        get: { showStatusPlayer || player.mainWindowClosed },
        set: { value in
          if !player.mainWindowClosed { showStatusPlayer = value }
        })
    ) {
      CompactPlayer(floating: false).environment(player)
    } label: {
      StatusLyric(player: player)
    }.menuBarExtraStyle(.window)
    Settings {
      Preferences().environment(library).environment(player).environment(updates)
    }
  }
}

extension View {
  func controlHint(_ action: String, shortcut: String? = nil) -> some View {
    accessibilityLabel(Text(verbatim: action))
      .hoverHint(shortcut.map { action + "  " + $0 } ?? action)
  }
}

struct Glyph<Icon: View>: View {
  let shortcut: String?
  let icon: Icon
  var label: String
  var size: CGFloat = 15
  let diameter: CGFloat
  let weight: Font.Weight
  var action: () -> Void
  init(
    _ icon: String, _ label: String, _ size: CGFloat = 15, weight: Font.Weight = .medium,
    diameter: CGFloat? = nil, shortcut: String? = nil,
    action: @escaping () -> Void
  ) where Icon == Image {
    self.init(
      icon: Image(systemName: icon), label, size, weight: weight, diameter: diameter,
      shortcut: shortcut, action: action
    )
  }
  init(
    icon: Icon, _ label: String, _ size: CGFloat, weight: Font.Weight = .medium,
    diameter: CGFloat? = nil, shortcut: String? = nil,
    action: @escaping () -> Void
  ) {
    self.shortcut = shortcut
    self.icon = icon
    self.label = label
    self.size = size
    self.diameter = diameter ?? size + 14
    self.weight = weight
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      icon.font(.system(size: size, weight: weight))
        .frame(width: diameter, height: diameter)
    }.controlButton(label, in: Circle(), shortcut: shortcut)
  }
}

struct Cover: View {
  let key: String
  let seed: String
  var radius: CGFloat = Design.coverRadius
  @Environment(\.displayScale) private var displayScale
  struct Request: Hashable {
    let key: String
    let pixels: Int
    let session: ObjectIdentifier
    let offline: Bool

    @MainActor init(key: String, pixels: Int) {
      self.key = key
      self.pixels = pixels
      session = ObjectIdentifier(AppNetwork.shared.session)
      offline = AppNetwork.shared.offline
    }
    var cacheKey: String { "\(pixels):" + key }
  }

  // Quantize sizes so live resizing doesn't start a new decoder at every pixel.
  nonisolated static func pixels(for side: CGFloat, scale: CGFloat) -> Int {
    let size = side * scale
    if size <= 96 { return 96 }
    if size <= 192 { return 192 }
    if size <= 384 { return 384 }
    return 640
  }

  private static let cache: NSCache<NSString, NSImage> = {
    let cache = NSCache<NSString, NSImage>()
    cache.countLimit = 160
    cache.totalCostLimit = 16 * 1024 * 1024
    return cache
  }()
  @State private var remote: (key: String, pixels: Int, image: NSImage)?
  init(
    _ key: String, _ radius: CGFloat = Design.coverRadius, seed: String = ""
  ) {
    self.seed = seed
    self.key = key
    self.radius = radius
  }
  @MainActor static func cached(_ request: Request) -> NSImage? {
    if let hit = cache.object(forKey: request.cacheKey as NSString) { return hit }
    // A compact player's thumbnail already fits a row. Never pin a large
    // album cover to a list, and never upscale a row for a larger surface.
    if request.pixels == 96 {
      return cache.object(forKey: ("192:" + request.key) as NSString)
    }
    return nil
  }

  @MainActor private static var pending = [Request: Task<NSImage?, Never>]()
  @MainActor private static var transfers = [Request: Task<Data?, Never>]()
  // Retain only a few small compressed responses across row → player transitions.
  private static let originals: NSCache<NSString, NSData> = {
    let cache = NSCache<NSString, NSData>()
    cache.countLimit = 6
    cache.totalCostLimit = 2 * 1024 * 1024
    return cache
  }()

  @MainActor private static var constrained = false
  @MainActor private static var background = false
  @MainActor private static var generation = 0

  @MainActor static func setPressure(_ stressed: Bool) {
    constrained = stressed
    adjustCache(purge: stressed)
  }

  @MainActor static func setBackground(_ closed: Bool, artwork: String?) {
    background = closed
    if closed {
      // Artwork is also used by Now Playing, the mini player and menu bar.
      for (request, job) in pending where request.key != artwork { job.cancel() }
      for (request, job) in transfers where request.key != artwork { job.cancel() }
    }
    // A small now-playing thumbnail stays available to the status player offline.
    let thumbnail =
      closed && !constrained
      ? artwork.flatMap { key in
        [192, 96, 384].lazy.compactMap { size in
          let token = "\(size):" + key
          return cache.object(forKey: token as NSString).map { (token, $0, size) }
        }.first
      } : nil
    adjustCache(purge: closed)
    if let (key, image, size) = thumbnail {
      cache.setObject(image, forKey: key as NSString, cost: size * size * 4)
    }
  }

  @MainActor private static func adjustCache(purge: Bool) {
    if purge {
      generation &+= 1
      cache.removeAllObjects()
      originals.removeAllObjects()
    }
    cache.countLimit = constrained ? 8 : background ? 16 : 160
    cache.totalCostLimit = (constrained ? 2 : background ? 3 : 16) * 1024 * 1024
    originals.countLimit = background || constrained ? 1 : 6
    originals.totalCostLimit = background || constrained ? 256 * 1024 : 2 * 1024 * 1024
  }

  nonisolated static func thumbnail(_ source: CGImageSource, pixels: Int = 640) -> CGImage? {
    // scaledToFill crops the long edge. Preserve detail for wide and portrait art.
    var limit = pixels
    if pixels < 640, let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let w = info[kCGImagePropertyPixelWidth] as? Int,
      let h = info[kCGImagePropertyPixelHeight] as? Int, min(w, h) > 0
    {
      limit = Int(min(640, ceil(Double(pixels) * Double(max(w, h)) / Double(min(w, h)))))
    }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceThumbnailMaxPixelSize: limit,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }

  // Two sizes of the same cover (row and now playing) share the in-flight transfer.
  @MainActor private static func download(_ key: String, session: URLSession) async -> Data? {
    if let bytes = originals.object(forKey: key as NSString) { return bytes as Data }
    let token = Request(key: key, pixels: 0)
    if let job = transfers[token], !job.isCancelled { return await job.value }
    let job = Task<Data?, Never> {
      guard let url = URL(string: key),
        let (bytes, response) = try? await session.data(from: url), bytes.count <= 10_000_000,
        (response as? HTTPURLResponse)?.statusCode == 200
      else { return nil }
      return bytes
    }
    transfers[token] = job
    defer { if transfers[token] == job { transfers[token] = nil } }
    return await job.value
  }

  @MainActor static func load(_ key: String, pixels: Int = 640) async -> NSImage? {
    guard !key.isEmpty, !Task.isCancelled else { return nil }
    let token = Request(key: key, pixels: pixels)
    if let cached = cached(token) { return cached }
    let online = key.hasPrefix("https://")
    if online && AppNetwork.shared.offline {
      for size in [640, 384, 192, 96] {
        if let image = cache.object(forKey: ("\(size):" + key) as NSString) { return image }
      }
      return nil
    }
    let session = AppNetwork.shared.session
    if let task = pending[token], !task.isCancelled { return await task.value }
    let epoch = generation
    let job = Task { @MainActor () -> NSImage? in
      let data = online ? await download(key, session: session) : nil
      guard !Task.isCancelled else { return nil }
      let photo = await Task.detached(priority: .utility) { () -> CGImage? in
        if online {
          guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
          }
          return thumbnail(source, pixels: pixels)
        }
        let file =
          key.hasPrefix("/")
          ? URL(fileURLWithPath: key)
          : (Bundle.main.url(forResource: key, withExtension: "jpg")
            ?? URL(fileURLWithPath: "Resources/" + key + ".jpg"))
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return thumbnail(source, pixels: pixels)
      }.value
      guard let photo, !Task.isCancelled else { return nil }
      let image = NSImage(cgImage: photo, size: .zero)
      guard epoch == generation else { return image }
      if let data, data.count <= 512 * 1024 {
        originals.setObject(data as NSData, forKey: key as NSString, cost: data.count)
      }
      cache.setObject(
        image, forKey: token.cacheKey as NSString, cost: photo.bytesPerRow * photo.height)
      return image
    }
    pending[token] = job
    defer { if pending[token] == job { pending[token] = nil } }
    return await job.value
  }

  var body: some View {
    GeometryReader { geo in
      let side = max(geo.size.width, geo.size.height)
      let pixels = Self.pixels(for: side, scale: displayScale)
      let request = Request(key: key, pixels: pixels)
      let image = remote?.key == key && remote?.pixels == pixels
        ? remote?.image : Self.cached(request)
      ZStack {
        if let cover = image ?? (remote?.key == key ? remote?.image : nil) {
          Image(nsImage: cover).resizable().scaledToFill()
        } else {
          AlbumPrint(name: seed.isEmpty ? key : seed)
        }
      }.frame(width: geo.size.width, height: geo.size.height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .task(id: request) {
          if remote?.key != key, remote != nil { remote = nil }
          guard !key.isEmpty else { return }
          let result = await Self.load(key, pixels: pixels)
          if !Task.isCancelled, let result, remote?.image !== result {
            remote = (key, pixels, result)
          }
        }
    }
  }
}

private struct SidebarMaterial: NSViewRepresentable {
  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.material = .sidebar
    view.blendingMode = .behindWindow
    view.state = .followsWindowActiveState
    return view
  }
  func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

enum Layout {
  static let sidebar: CGFloat = 208
  static let playerWidth: CGFloat = 780
  static let playerHeight: CGFloat = 56
  static let playerBottom: CGFloat = 18
  static let indicatorBottom = playerHeight + playerBottom
  static let endSpace = indicatorBottom + 24
  static func navigationStart(_ width: CGFloat) -> CGFloat {
    sidebar + inset(width - sidebar)
  }
  // Balance the two flexible spaces around search using the unified toolbar's outer margins.
  static let toolbarOrigin: CGFloat = 92
  static let toolbarTrailing: CGFloat = 4
  static let listeningTitleWidth: CGFloat = 150
  static func toolsWidth(listening: Bool) -> CGFloat { listening ? 210 : 150 }
  static func navigationWidth(listening: Bool) -> CGFloat {
    sidebar + toolsWidth(listening: listening) + toolbarTrailing - toolbarOrigin
  }
  static let compactThreshold: CGFloat = 1000
  static let compactSearch: CGFloat = 276
  static let regularSearch: CGFloat = 410
  // Leave room for the full category menu and always expose the current selection.
  static func visibleTopics(_ labels: [String], selected: Int, width: CGFloat) -> [Int] {
    guard labels.indices.contains(selected) else { return [] }
    let widest = CGFloat(labels.map(\.count).max() ?? 0) * 14
    let gap: CGFloat = width > 800 ? 26 : 20
    let count = min(10, max(2, Int((width - 106) / (widest + gap))))
    var result = Array(labels.indices.prefix(count))
    if !result.contains(selected) { result[result.count - 1] = selected }
    return result
  }
  static func columns(_ width: CGFloat) -> Int {
    max(4, min(8, Int((width - inset(width) * 2 + 20) / 171)))
  }
  static func inset(_ width: CGFloat) -> CGFloat { width < 760 ? 22 : 34 }
}

private struct SidebarSectionHeader: View {
  enum Section: String {
    case library = "资料库"
    case playlists = "我的歌单"
  }
  private enum Focus { case title, menu }
  let section: Section
  @Binding var expanded: Bool
  @Environment(Library.self) private var lib
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @FocusState private var focus: Focus?
  @State private var hovering = false

  @ViewBuilder private var createActions: some View {
    Button("新建歌单…") { lib.beginPlaylist() }
    Button("新建智能歌单…") { lib.ruleDraft = Playlist(name: "", rule: SmartRule()) }
  }

  var body: some View {
    let reveal = hovering || focus != nil || voiceOver
    HStack(spacing: 0) {
      Button {
        withAnimation(reduceMotion ? nil : Design.hover) { expanded.toggle() }
      } label: {
        HStack(spacing: 5) {
          Text(section.rawValue).font(.system(size: 11, weight: .semibold))
          Image(systemName: "chevron.right")
            .font(.system(size: 8, weight: .semibold)).frame(width: 9, height: 9)
            .rotationEffect(.degrees(expanded ? 90 : 0)).accessibilityHidden(true)
        }
        .foregroundStyle(hovering || focus != nil ? Color.primary : Color.secondary)
        .padding(.leading, 7).frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain).focused($focus, equals: .title)
      .accessibilityLabel(section.rawValue)
      .accessibilityValue(expanded ? "已展开" : "已收起")
      .contextMenu { if section == .playlists { createActions } }
      if section == .playlists {
        Menu { createActions } label: {
          Image(systemName: "plus").font(.system(size: 12, weight: .medium))
            .frame(width: 24, height: 24)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(.secondary).fixedSize()
        .frame(width: 24, height: 24).controlMenu("新建歌单或智能歌单", in: Circle())
        .focused($focus, equals: .menu)
        .opacity(reveal ? 1 : 0).allowsHitTesting(reveal)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: reveal)
      }
    }
    // Track the entire row, including the reserved menu space, as one hover target.
    .padding(.trailing, 6).contentShape(Rectangle()).onHover { hovering = $0 }
    .padding(.top, 12)
  }
}

struct Sidebar: View {
  let sidebarWidth: CGFloat
  @Environment(\.navigationBlue) private var navigationBlue
  @Environment(Library.self) private var lib
  @AppStorage("showArtists") var showArtists = true
  @AppStorage("showRecords") var showRecords = true
  @AppStorage("sidebarLibraryExpanded") private var libraryExpanded = true
  @AppStorage("sidebarPlaylistsExpanded") private var playlistsExpanded = true
  @State private var expandedFolders = Set<String>()
  @State private var filing: Playlist?
  @State private var folder = ""
  @State private var deleting: Playlist?
  @State private var renaming: Playlist?
  @State private var newName = ""
  private func listRow(_ list: Playlist) -> some View {
    row(.list(list.id), list.rule == nil ? "music.note.list" : "sparkles", list.name)
      .dropDestination(for: String.self) { keys, _ in
        guard keys.first == lib.dragKey, list.rule == nil else { return false }
        lib.data.collect(lib.dragged, into: list.id)
        return true
      }
      .contextMenu {
        Button(list.pinned == true ? "取消置顶" : "置顶") {
          lib.editList(list.id) { $0.pinned = list.pinned != true }
        }
        Button("重命名…") {
          newName = list.name
          renaming = list
        }
        if list.rule != nil { Button("编辑规则…") { lib.ruleDraft = list } }
        Button("移到文件夹…") {
          folder = list.folder ?? ""
          filing = list
        }
        Divider()
        Button("选择封面…") { lib.changeArt(list.id) }
        if list.artwork != nil { Button("恢复自动封面") { lib.editList(list.id) { $0.artwork = nil } } }
        Divider()
        Button("导出歌单…") {
          do {
            _ = try LibraryArchive(
              collection: CollectionData(lists: [list]), playlistOnly: true
            ).export(
              list.name)
          } catch { lib.notice = error.localizedDescription }
        }
        Divider()
        if list.following != nil { Button("取消关注") { lib.editList(list.id) { $0.following = nil } } }
        Button("删除歌单…", role: .destructive) { deleting = list }
      }

  }
  private func folderExpansion(_ name: String) -> Binding<Bool> {
    Binding(get: { expandedFolders.contains(name) }) { expanded in
      if expanded { expandedFolders.insert(name) } else { expandedFolders.remove(name) }
    }
  }
  @ViewBuilder private var playlists: some View {
    ForEach(lib.data.lists.filter { $0.pinned == true }) { list in listRow(list) }
    let remaining = lib.data.lists.filter { $0.pinned != true }
    ForEach(remaining.filter { ($0.folder ?? "").isEmpty }) { list in listRow(list) }
    ForEach(Set(remaining.compactMap(\.folder)).filter { !$0.isEmpty }.sorted(), id: \.self) {
      folder in
      DisclosureGroup(folder, isExpanded: folderExpansion(folder)) {
        ForEach(remaining.filter { $0.folder == folder }) { list in listRow(list) }
      }.padding(.horizontal, 8)
    }
    if lib.data.lists.isEmpty {
      Button {
        lib.guide.open(.migration)
      } label: {
        Label("从 LX 迁移", systemImage: "square.and.arrow.down")
          .font(.system(size: 13)).foregroundStyle(.secondary).padding(.leading, 12).padding(
            .top, 6)
      }.buttonStyle(.plain)
    }
  }
  func row(_ page: Page, _ icon: String, _ title: String? = nil) -> some View {
    let selected: Bool
    if lib.listening {
      selected = false
    } else if case .shelf(let item) = lib.page {
      selected = page == (item.chart ? .charts : .browse)
    } else {
      selected = page == lib.page
    }
    return Button {
      lib.go(page)
    } label: {
      SidebarRowLabel(location: .main, icon: icon, title: title ?? page.title, selected: selected)
    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : []).hoverHint(
      title ?? page.title)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          row(.discover, "house")
          row(.browse, "square.grid.2x2")
          row(.charts, "list.number")
          row(.radio, "dot.radiowaves.left.and.right")
          SidebarSectionHeader(section: .library, expanded: $libraryExpanded)
          if libraryExpanded {
            row(.recent, "clock")
            row(.memories, "calendar")
            row(.likes, "heart")
            if showArtists { row(.directories(false), "music.mic") }
            if showRecords { row(.directories(true), "square.stack") }
            row(.downloads, "tray.and.arrow.down")
            row(.local, "music.note").contextMenu { Button("导入音乐…") { lib.chooseFiles() } }
          }
          SidebarSectionHeader(section: .playlists, expanded: $playlistsExpanded)
          if playlistsExpanded { playlists }
        }.padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 12)
      }.scrollIndicators(.hidden)
        .onChange(of: lib.data.lists.count) { old, new in
          if !playlistsExpanded, new > old, case .list(let id) = lib.page,
            lib.data.lists.last?.id == id
          {
            playlistsExpanded = true
          }
        }
      Divider().opacity(0.52)
      HStack(spacing: 6) {
        Button {
          lib.showSources = true
        } label: {
          HStack(spacing: 9) {
            Image(systemName: "waveform").font(.system(size: 15, weight: .medium))
              .foregroundStyle(navigationBlue).frame(width: 28, height: 28).background(
                navigationBlue.opacity(0.1), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
              Text("播放音源与导入").font(.system(size: 12, weight: .medium))
              Text(lib.active?.name ?? "选择播放音源").font(.system(size: 11)).foregroundStyle(.secondary)
                .lineLimit(1)
            }
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).hoverHint("播放音源与导入  ⇧⌘,")
        Spacer(minLength: 0)
        SettingsLink {
          Image(systemName: "gearshape").font(.system(size: 15)).frame(width: 30, height: 30)
        }
        .controlButton("设置", in: Circle(), shortcut: "⌘,")
      }.padding(.horizontal, 16).frame(height: 58)
    }.frame(width: sidebarWidth)
      .alert(
        "歌单文件夹", isPresented: Binding(get: { filing != nil }, set: { if !$0 { filing = nil } }),
        presenting: filing
      ) { list in
        TextField("文件夹名称，留空移出", text: $folder)
        Button("取消", role: .cancel) {}
        Button("移动") {
          lib.editList(list.id) { $0.folder = folder.trimmingCharacters(in: .whitespaces) }
        }
      }
      .background(SidebarMaterial().ignoresSafeArea())
      .alert(
        "重命名歌单", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
      ) {
        TextField("歌单名称", text: $newName)
        Button("取消", role: .cancel) {}
        Button("保存") {
          if let i = lib.data.lists.firstIndex(where: { $0.id == renaming?.id }) {
            lib.data.lists[i].name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
          }
        }.disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      .alert(
        "删除「\(deleting?.name ?? "")」？",
        isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
      ) {
        Button("取消", role: .cancel) {}
        Button("删除", role: .destructive) {
          if let deleting {
            lib.data.lists.removeAll { $0.id == deleting.id }
            if lib.page == .list(deleting.id) { lib.go(.discover) }
          }
        }
      } message: {
        Text("仅删除 Miyuvo 中的歌单，保留所有音频文件。")
      }
  }
}

struct Shell: View {
  @AppStorage("sidebarWidth") var savedWidth = 208.0
  @State private var dragStart: CGFloat?
  @State private var compactToolbar: Bool?
  @State private var caretToRestore: NSRange?
  var sidebarWidth: CGFloat {
    min(max(182, CGFloat(savedWidth)), min(288, width - 682 - (lib.queuePanel ? 269 : 0)))
  }
  let width: CGFloat
  @Environment(\.openSettings) private var openSettings
  @AppStorage("settingsTab") private var settingsTab = SettingsTab.general
  @Environment(Library.self) var lib
  @Environment(Player.self) var player
  @State private var name = ""
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var over = false
  private var layout: some View {
    HStack(spacing: 0) {
      Sidebar(sidebarWidth: sidebarWidth).overlay(alignment: .trailing) {
        Color.clear.frame(width: 5).contentShape(Rectangle())
          .onTapGesture(count: 2) { savedWidth = 208 }
          .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global).onChanged { event in
              if dragStart == nil { dragStart = sidebarWidth }
              savedWidth = min(
                288, max(182, Double((dragStart ?? sidebarWidth) + event.translation.width)))
            }.onEnded { _ in dragStart = nil })
      }
      VStack(spacing: 0) {
        Group {
          if lib.deferredBrowser {
            Color.clear
          } else {
            LibraryPane(width: width - sidebarWidth - (lib.queuePanel ? 269 : 0))
          }
        }
          .contentMargins(.bottom, Layout.indicatorBottom, for: .scrollIndicators)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color(nsColor: .textBackgroundColor).ignoresSafeArea())
          .overlay(alignment: .bottom) {
            if !lib.listening {
              BottomBar().background(.background.opacity(0.32), in: Capsule()).frame(
                maxWidth: Layout.playerWidth
              )
              .padding(.horizontal, 24).padding(.bottom, Layout.playerBottom)
            }
          }
          .opacity(lib.listening ? 0 : 1)
          .allowsHitTesting(!lib.listening)
          .accessibilityHidden(lib.listening)
          .disabled(lib.listening)
          .overlay {
            if lib.listening { ListeningView { playbackFailure } }
          }
          .overlay(alignment: .bottom) {
            GuideBubble(search: false)
              .padding(.bottom, lib.listening ? 10 : Layout.indicatorBottom + 8)
          }
          .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: lib.listening)
        if !lib.listening { playbackFailure }
      }.background(Color(nsColor: .textBackgroundColor))
      if lib.queuePanel {
        Divider()
        QueuePanel()
      }
    }
  }
  var body: some View {
    @Bindable var lib = lib
    // Leave the native toolbar attached while the expensive content is gone.
    Group {
      if player.contentReleased { Color.clear } else { layout }
    }
      .background(WindowInput(library: lib, player: player).frame(width: 0, height: 0))
      .background(VisibilityReader(player: player, reduce: reduceMotion))
      .onChange(of: width >= 1160, initial: true) { _, wide in
        lib.wide = wide
        if !wide && lib.queuePanel {
          lib.queuePanel = false
          lib.toggleQueue()
        }
      }
      .overlay(alignment: .topLeading) {
        if lib.searchFocus.showingPanel && !lib.listening {
          AnchoredSearchPanel(
            windowWidth: width, sidebarWidth: sidebarWidth, queueOpen: lib.queuePanel)
        }
      }
      .onChange(of: width < Layout.compactThreshold, initial: true) { updateToolbarSize() }
      .onChange(of: lib.query) { updateToolbarSize() }
      .onChange(of: lib.searchFocus.showingPanel) { updateToolbarSize() }
      .toolbarBackground(.hidden, for: .windowToolbar)
      .toolbar {
        if #available(macOS 26.0, *) {
          ToolbarItem(placement: .navigation) { navigation }
            .sharedBackgroundVisibility(.hidden)
          ToolbarSpacer(.flexible, placement: .primaryAction)
          // Distinct items let AppKit release the old minimum width instead of
          // putting the import button in the overflow menu after a resize.
          if compactToolbar ?? (width < Layout.compactThreshold) {
            ToolbarItem(placement: .primaryAction) { searchBar(Layout.compactSearch) }
              .sharedBackgroundVisibility(.hidden)
          } else {
            ToolbarItem(placement: .primaryAction) { searchBar(Layout.regularSearch) }
              .sharedBackgroundVisibility(.hidden)
          }
          ToolbarSpacer(.flexible, placement: .primaryAction)
          ToolbarItem(placement: .primaryAction) { toolbarTools }.sharedBackgroundVisibility(
            .hidden)
        } else {
          ToolbarItem(placement: .navigation) { navigation }
          ToolbarItem(placement: .principal) {
            searchBar(width < Layout.compactThreshold ? Layout.compactSearch : Layout.regularSearch)
          }
          ToolbarItem(placement: .primaryAction) { toolbarTools }
        }
      }
      .dropDestination(for: URL.self) { urls, _ in
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return false }
        lib.load(files)
        return true
      } isTargeted: {
        over = $0
      }
      .overlay {
        if over {
          RoundedRectangle(cornerRadius: 15).stroke(Color.accentColor, lineWidth: 3)
            .allowsHitTesting(
              false)
        }
      }
      .background {
        if lib.searchFocus.active == nil && !lib.showCreate && !lib.guide.presented && !lib.listening {
          Button("") { player.toggle() }.keyboardShortcut(.space, modifiers: []).frame(
            width: 0, height: 0
          ).opacity(0)
        }
      }
      .modifier(DownloadConfirmation(downloads: lib.downloads))
      .sheet(item: $lib.ruleDraft) { RuleEditor(list: $0) }
      .onChange(of: player.current?.id) { _, id in if id == nil { lib.listening = false } }
      .onChange(of: lib.listening) { _, shown in
        if shown {
          lib.searchFocus.dismiss()
          lib.guide.dismiss(.playback)
          lib.guide.dismiss(.tracks)
          lib.guide.offer(.immersive)
        } else { lib.guide.dismiss(.immersive) }
      }
      .alert(
        "搜索别名",
        isPresented: Binding(
          get: { lib.aliasSong != nil }, set: { if !$0 { lib.aliasSong = nil } }),
        presenting: lib.aliasSong
      ) { song in
        TextField("在我的音乐中使用，留空清除", text: $lib.aliasName)
        Button("取消", role: .cancel) {}
        Button("保存") {
          let value = lib.aliasName.trimmingCharacters(in: .whitespacesAndNewlines)
          if lib.data.aliases == nil { lib.data.aliases = [:] }
          lib.data.aliases?[song.id] = value.isEmpty ? nil : value
        }
      }
      .alert("新建歌单", isPresented: $lib.showCreate) {
        TextField("歌单名称", text: $name)
        Button("取消", role: .cancel) {
          name = ""
          lib.creatingWith = []
        }
        Button("创建") {
          lib.create(name.trimmingCharacters(in: .whitespacesAndNewlines))
          name = ""
        }
        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      .alert(
        "Miyuvo",
        isPresented: Binding(
          get: { lib.notice != nil && lib.notice != player.failure && !lib.guide.presented },
          set: { if !$0 { lib.notice = nil } })
      ) {
        Button("好", role: .cancel) { lib.notice = nil }
      } message: {
        Text(lib.notice ?? "")
      }
      .onAppear(perform: activateWindow)
  }
  private func activateWindow() {
    NSApplication.shared.activate(ignoringOtherApps: true)
    NSApplication.shared.windows.first?.isMovableByWindowBackground = true
    #if DEBUG
      if ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] != nil,
        ProcessInfo.processInfo.environment["MIYUVO_PAGE"] == "listening"
      {
        player.lyrics = Line.parse(
          """
          [00:00]天刚亮
          [00:08]窗边的风翻过一页
          [00:15]街角的咖啡正好
          [00:22]让时间慢慢走
          [00:29]第一束光落在肩头
          [00:36]湖面轻轻晃动
          [00:42]留一段清晨给自己
          [00:50]随风停留
          [00:58]等一场日出
          """)
        let env = ProcessInfo.processInfo.environment
        if let value = env["MIYUVO_LYRIC_SIZE"].flatMap(Double.init) { player.words.size = value }
        if let value = env["MIYUVO_LYRIC_ALIGNMENT"].flatMap(LyricAlignment.init(rawValue:)) {
          player.words.alignment = value
        }
        if let sample = env["MIYUVO_LYRIC_SAMPLE"] {
          let verses = [
            "小巷里的灯还没有熄灭", "山的那边天刚亮", "一封信搁在窗台上",
            "窗边的风翻过一页", "街角的咖啡正好", "让时间慢慢走",
            "清晨的车站有人轻轻挥手", "第一束光落在肩头", "湖面轻轻晃动",
            "留一段清晨给自己", "在海风经过的地方停留", "等一场日出",
            "天边的云慢慢飘过山坡", "远处的灯塔还亮着", "再走一段路",
          ]
          player.lyrics = verses.enumerated().map { i, verse in
            let text =
              sample == "long" && i == 7
              ? "沿着那条开满了花的小路走过长长的石桥听见河水轻轻唱歌"
              : verse
            return Line(
              id: i, time: Double(i * 4),
              text: sample == "translated"
                ? "Morning light is drifting through the trees\n" + text : text)
          }
        }
        player.seek(31)
        if env["MIYUVO_LYRIC_STEP"] == "1" {
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { player.seek(34) }
        }
        lib.listening = true
      }
      if ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] != nil,
        ProcessInfo.processInfo.environment["MIYUVO_PAGE"] == "instrumental"
      {
        lib.listening = true
      }
      if ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] != nil,
        ProcessInfo.processInfo.environment["MIYUVO_PAGE"] == "mini"
      {
        player.panels.toggleMini(player)
      }
      if ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] != nil {
        switch ProcessInfo.processInfo.environment["MIYUVO_PAGE"] {
        case "history":
          lib.provider = .library
          lib.rememberSearch = true
          for term in ["月亮与潮汐", "夜空中最亮的星", "A Little Blue", "周杰伦", "夜曲", "日落之前", "晴天"] {
            lib.query = term
            lib.search()
          }
          lib.go(.recent)
          lib.query = ProcessInfo.processInfo.environment["MIYUVO_QUERY"] ?? ""
          DispatchQueue.main.async { lib.focusSearch() }
        case "sources":
          if ProcessInfo.processInfo.environment["MIYUVO_SOURCE_FIXTURE"] == "1" {
            lib.scripts = ["主音源", "山谷", "海岸", "山谷", "远方"].enumerated().map { i, name in
              Script(id: "demo-\(i)", name: name, script: "// preview \(i)")
            }
            lib.scripts[0].origin = .online(
              host: "music.example", link: "https://music.example/demo.js")
            lib.scripts[1].origin = .list(path: lib.root.appending(path: "user_api.json").path)
            lib.scripts[2].script = lib.scripts[1].script
            let sample = lib.root.appending(path: "山谷.js")
            try? lib.scripts[3].script.write(to: sample, atomically: true, encoding: .utf8)
            lib.scripts[3].origin = .local(
              path: sample.path, identity: SourceOrigin.Identity(sample))
            lib.activeID = "demo-0"
            lib.fallbackIDs = ["demo-2", "demo-1"]
          }
          lib.showSources = true
        case "timed": player.setSleep(minutes: 15)
        default: break
        }
      }
      if ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] != nil {
        let scenario = ProcessInfo.processInfo.environment["MIYUVO_SCENARIO"]
        if scenario == "queue" || scenario == "queue-failure" {
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { lib.queuePanel = true }
        }
        switch scenario {
        case "failure", "queue-failure":
          if player.current != nil {
            player.queue[player.index].source = "wy"
            player.queue[player.index].meta = "{}"
          }
          player.failure = "暂时无法获取这首歌曲的播放地址。请检查网络连接，或切换到其他可用的播放音源。"
          lib.notice = player.failure
        case "waiting":
          player.playing = true
          player.waiting = true
        case "history-queue": lib.queuePanel = true
        default: break
        }
      }
      capturePreview()
    #endif
  }
  @ViewBuilder private var playbackFailure: some View {
    if let failure = player.failure, failure == lib.notice, !lib.showSources {
      let savedOnly = player.current.map { player.downloadsOnly.contains($0.id) } ?? false
      HStack(spacing: 10) {
        Text(failure).lineLimit(2).hoverHint(failure).frame(maxWidth: 290, alignment: .leading)
        Button("重试") {
          lib.notice = nil
          player.toggle()
        }
        MoreActions("播放诊断与设置") {
          Button("播放诊断…") {
            settingsTab = .playback
            openSettings()
          }
          Button("音效与输出…") {
            lib.notice = nil
            settingsTab = .sound
            openSettings()
          }
          if player.current?.local == false && !savedOnly {
            Button("网络设置…") {
              lib.notice = nil
              settingsTab = .network
              openSettings()
            }
          }
          if player.current?.needsSource == true && !savedOnly && !AppNetwork.shared.offline {
            if let duration = player.alternativeDuration {
              Button("仍播放此音频（" + duration + "）") {
                lib.notice = nil
                player.playUnverified()
              }
            } else if let song = player.current, let other = lib.data.otherVersion(of: song) {
              Button("播放 " + other.artist + " 版（" + clock(other.duration) + "）") {
                lib.notice = nil
                player.playAlternative(other)
              }
            }
          }
        }
        if savedOnly, let song = player.current, let file = lib.downloads.record(song.id),
          !file.available
        {
          Button("重新定位文件…") { lib.downloads.locate(file) }
        } else if player.current?.needsSource == true && !savedOnly && !AppNetwork.shared.offline {
          Button("切换播放音源…") {
            lib.notice = nil
            lib.showSources = true
          }
        }
        Glyph("xmark", "关闭提示", 12) { lib.notice = nil }
      }.padding(.vertical, 9).padding(.horizontal, 14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 18).padding(.bottom, 12)
    }
  }
  private var toolOpacity: Double {
    lib.controlsIdle && player.playing && !reduceMotion && !NSWorkspace.shared.isVoiceOverEnabled
      ? 0.045 : 1
  }
  private var toolbarTools: some View {
    Group {
      if lib.listening {
        PlaybackTools(immersive: true).accessibilityElement(children: .contain)
          .padding(.horizontal, 7).frame(height: 34)
          .miyuvoGlass(in: Capsule(), backingOpacity: 0.06)
          .opacity(toolOpacity).animation(reduceMotion ? nil : Design.hover, value: toolOpacity)
      } else {
        tools
      }
    }.frame(
      width: Layout.toolsWidth(listening: lib.listening), alignment: .trailing)
  }

  private var navigation: some View {
    Group {
      if lib.listening {
        Glyph("chevron.down", "收起正在播放", 14, diameter: 34, shortcut: "Esc") {
          lib.listening = false
        }.miyuvoGlass(in: Circle())
          .opacity(toolOpacity).animation(reduceMotion ? nil : Design.hover, value: toolOpacity)
      } else {
        HStack(spacing: 4) {
          Glyph("chevron.left", "返回", 14, shortcut: "⌘[") { lib.back() }.disabled(!lib.hasPast)
          Glyph("chevron.right", "前进", 14, shortcut: "⌘]") { lib.forward() }.disabled(
            !lib.hasFuture)
        }.padding(.horizontal, 4).frame(height: 34).miyuvoGlass(in: Capsule())
          .overlay {
            Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1, height: 16)
              .allowsHitTesting(false).accessibilityHidden(true)
          }
      }
    }
    .padding(.leading, sidebarWidth + Layout.inset(width - sidebarWidth) - Layout.toolbarOrigin)
    .frame(
      width: Layout.navigationWidth(listening: lib.listening) + sidebarWidth - Layout.sidebar,
      alignment: .leading)
  }
  @ViewBuilder var tools: some View {
    if lib.exploring {
      Color.clear.frame(height: 1).allowsHitTesting(false)
    } else {
      Button {
        lib.chooseFiles()
      } label: {
        Label("导入音乐", systemImage: "plus")
          .labelStyle(.titleAndIcon).font(.system(size: 12, weight: .medium))
          .padding(.horizontal, 13).frame(height: 34)
      }.buttonStyle(ControlButtonStyle(shape: Capsule(), hint: "导入本地音乐  ⌘O"))
        .miyuvoGlass(in: Capsule()).padding(.trailing, 4)
    }
  }
  private func updateToolbarSize() {
    guard #available(macOS 26.0, *) else { return }
    let compact = width < Layout.compactThreshold
    guard compactToolbar != compact else { return }
    if compactToolbar != nil, lib.searchFocus.showingPanel,
      let editor = lib.searchFocus.toolbar?.currentEditor() as? NSTextView
    {
      // Finish the user's composition before replacing the field.
      guard !editor.hasMarkedText() else { return }
      caretToRestore = editor.selectedRange()
    }
    compactToolbar = compact
  }
  private func searchBar(_ width: CGFloat) -> some View {
    Group {
      if lib.listening {
        let status = player.playbackStatus
        Button {
          lib.presentation(.information).wrappedValue.toggle()
        } label: {
          Text(status).font(.headline)
        }.buttonStyle(.plain)
          .popover(isPresented: lib.presentation(.information)) {
            PlaybackInformation()
          }
          .hoverHint("查看播放信息与诊断" + (player.route.isEmpty ? "" : "\n" + player.route))
          .frame(width: Layout.listeningTitleWidth, height: 34)
          .opacity(toolOpacity).animation(reduceMotion ? nil : Design.hover, value: toolOpacity)
      } else {
        @Bindable var library = lib
        SearchBox(role: .toolbar, text: $library.query, width: width).environment(lib)
          .onAppear {
            if let caret = caretToRestore {
              caretToRestore = nil
              DispatchQueue.main.async {
                guard let field = lib.searchFocus.toolbar, let window = field.window,
                  window.isKeyWindow, window.makeFirstResponder(field),
                  let editor = field.currentEditor() as? NSTextView,
                  NSMaxRange(caret) <= editor.string.utf16.count
                else { return }
                editor.setSelectedRange(caret)
              }
            } else if lib.focusWhenReady {
              DispatchQueue.main.async { lib.focusSearch() }
            }
          }
      }
    }
  }
  #if DEBUG
    func capturePreview() {
      guard let path = ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] else { return }
      if let target = NSApp.windows.first(where: { $0.frame.width > 800 }),
        let value = ProcessInfo.processInfo.environment["MIYUVO_WIDTH"], let w = Double(value)
      {
        target.setFrame(NSRect(x: 50, y: 50, width: w, height: w < 950 ? 610 : 900), display: true)
        if ProcessInfo.processInfo.environment["MIYUVO_ACTIVE_PREVIEW"] == "1" {
          NSApp.setActivationPolicy(.regular)
          NSApp.activate(ignoringOtherApps: true)
          target.makeKeyAndOrderFront(nil)
        }
      }
      if let start = ProcessInfo.processInfo.environment["MIYUVO_MEASURE_START"].flatMap(
        Double.init)
      {
        PreviewPerformance.run(start: start, library: lib, player: player)
        return
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
        if let target = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 800 }),
          let value = ProcessInfo.processInfo.environment["MIYUVO_WIDTH"], let w = Double(value)
        {
          target.setFrame(
            NSRect(x: 50, y: 50, width: w, height: w < 950 ? 610 : 900), display: true)
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
        guard
          let view = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 800 })?
            .contentView
        else { return }
        if let window = view.window, let close = window.standardWindowButton(.closeButton) {
          print(
            "active", window.isKeyWindow, "close", close.convert(close.bounds, to: nil), "window",
            window.frame.size, "layout",
            window.contentLayoutRect)
        }
        let key = ProcessInfo.processInfo.environment["MIYUVO_THEME"] ?? "dark"
        let canvas =
          NSApp.windows.first(where: { $0.isVisible && $0 is NSPanel && $0.frame.width == 320 })?
          .contentView ?? view.window?.attachedSheet?.contentView ?? view.superview ?? view
        if let rep = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds) {
          canvas.cacheDisplay(in: canvas.bounds, to: rep)
          try? rep.representation(using: .png, properties: [:])?.write(
            to: URL(fileURLWithPath: path + key + ".png"))
        }
        exit(0)
      }
    }
  #endif
}
