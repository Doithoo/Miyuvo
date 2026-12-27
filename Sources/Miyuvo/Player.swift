import AVFoundation
import MediaPlayer
import SwiftUI

enum LoopMode: Int {
  case off, all, one
  var hint: String { label + " · 切换到" + next.label }
  var next: Self { Self(rawValue: (rawValue + 1) % 3) ?? .off }
  var label: String { ["顺序播放", "列表循环", "单曲循环"][rawValue] }
}

struct Line: Identifiable, Equatable {
  let id: Int
  let time: Double
  let text: String
  var cues: [WordCue] = []
  static func parse(_ text: String) -> [Line] {
    var lines = [Double: [String]]()
    var offset = 0.0
    for raw in text.components(separatedBy: .newlines) {
      var rest = raw.trimmingCharacters(in: .whitespaces)
      if let timed = WordCue.convert(rest) { rest = timed }
      var stamps = [Double]()
      while rest.first == "[", let end = rest.firstIndex(of: "]") {
        let tag = rest[rest.index(after: rest.startIndex)..<end]
        let parts = tag.split(separator: ":")
        guard parts.count == 2 else { break }
        if parts[0].lowercased() == "offset", let ms = Int(parts[1]) {
          offset = Double(ms) / 1000
        } else if let m = Int(parts[0]), m >= 0, let sec = Double(parts[1]), (0..<60).contains(sec)
        {
          stamps.append(Double(m) * 60 + sec)
        } else {
          break
        }
        rest = String(rest[rest.index(after: end)...])
      }
      let words = rest.trimmingCharacters(in: .whitespaces)
      guard !words.isEmpty else { continue }
      for time in stamps where lines[time]?.contains(words) != true {
        lines[time, default: []].append(words)
      }
    }
    return lines.keys.sorted().enumerated().map { i, t in
      var parts = lines[t, default: []]
      let cues = WordCue.parse(parts.first ?? "", offset: offset)
      if !cues.isEmpty { parts[0] = cues.map(\.text).joined() }
      return Line(id: i, time: max(0, t - offset), text: parts.joined(separator: "\n"), cues: cues)
    }
  }
  static func active(_ lines: [Line], at time: Double) -> Int? {
    var lo = 0
    var hi = lines.count
    while lo < hi {
      let mid = (lo + hi) / 2
      if lines[mid].time <= time { lo = mid + 1 } else { hi = mid }
    }
    return lo == 0 ? nil : lo - 1
  }
}

@MainActor @Observable final class Transport {
  @ObservationIgnored var onTime: (() -> Void)?
  // Clock labels observe integer boundaries. Seeking, lyrics and the track
  // continue to use the original subsecond position.
  private(set) var displaySecond = 0.0
  var elapsed: Double = 0 {
    didSet {
      guard elapsed != oldValue else { return }
      let second = elapsed.isFinite ? max(0, elapsed.rounded(.down)) : 0
      if second != displaySecond { displaySecond = second }
      onTime?()
    }
  }
  var duration: Double = 0
}

@MainActor @Observable final class Player {
  let library: Library
  let sync = LibrarySync()
  func resumeShared(_ position: SharedPosition) {
    guard position.track.valid else { return }
    downloadsOnly = []
    queue = [position.track.song]
    order = PlaybackOrder()
    start(0, from: Double(position.elapsed))
  }
  let outputs = OutputMonitor()
  static let speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
  var speed = 1.0 {
    didSet {
      if system { UserDefaults.standard.set(speed, forKey: "speed") }
      local?.setSpeed(speed)
      if av.rate != 0 && current?.live != true { av.rate = Float(speed) }
      syncSystem()
    }
  }
  private var playbackRate: Double { current?.live == true ? 1 : speed }
  func chooseOutput(_ uid: String) {
    guard uid != outputs.selection else { return }
    let resume = playing
    reset()
    outputs.selection = uid
    outputs.refresh()
    if system { UserDefaults.standard.set(uid, forKey: "outputDevice") }
    if resume { start(index, from: progress.elapsed, resuming: true) }
    syncSystem()
  }
  private func checkOutput() -> Bool {
    guard outputs.selection.isEmpty || outputs.selected != nil else {
      reset()
      failure = "所选输出设备不可用，请在「设置 → 音效」中切换。"
      library.notice = failure
      syncSystem()
      return false
    }
    return true
  }
  var skipErrors = true {
    didSet { if system { UserDefaults.standard.set(skipErrors, forKey: "skipErrors") } }
  }
  var blocks = BlockRules() {
    didSet {
      invalidateNext()
      if system {
        UserDefaults.standard.set(try? JSONEncoder().encode(blocks), forKey: "blockRules")
      }
    }
  }
  private var automaticStart = false
  private var failures = 0
  func interruptOutput() {
    guard playing || waiting else { return }
    reset()
    syncSystem()
    library.notice = "音频输出设备已切换或断开，播放已暂停。"
  }
  let panels = FloatingPanels()
  let shortcuts = Shortcuts()
  func enableKeys(_ enabled: Bool) {
    shortcuts.setup(self, enabled: enabled)
    if system { UserDefaults.standard.set(shortcuts.enabled, forKey: "globalKeys") }
  }
  let progress = Transport()
  private(set) var pulse = PlaybackPulse(demand: .off)
  @ObservationIgnored private var pulseReaders = [UUID: PlaybackPulse.Demand]()

  func requestPulse(_ demand: PlaybackPulse.Demand, id: UUID) {
    pulseReaders[id] = demand == .off ? nil : demand
    updatePulseDemand()
  }

  private var pulseDemand: PlaybackPulse.Demand {
    guard motionActive(reduce: false) else { return .off }
    if pulseReaders.values.contains(.spectrum) { return .spectrum }
    return pulseReaders.isEmpty ? .off : .meter
  }

  private func updatePulseDemand() {
    pulse.setDemand(pulseDemand)
  }

  private(set) var mainWindowClosed = false
  private(set) var contentReleased = false
  @ObservationIgnored private var releaseContent: Task<Void, Never>?
  @ObservationIgnored private var idleAudio: Task<Void, Never>?
  @ObservationIgnored private var shuttingDown = false
  var mainWindowVisible = true

  func setMainWindowClosed(_ closed: Bool) {
    guard !shuttingDown, mainWindowClosed != closed else { return }
    mainWindowClosed = closed
    releaseContent?.cancel()
    releaseContent = nil
    if closed {
      // A quick reopen should reuse the live list, including its current scroll view.
      releaseContent = Task { [weak self] in
        do { try await Task.sleep(for: .seconds(3)) } catch { return }
        guard !Task.isCancelled else { return }
        self?.releaseClosedWindow()
      }
      mainWindowVisible = false
      visualsVisible = false
      library.closePresentation()
    } else {
      if (!contentReleased && !library.deferredBrowser)
        || UserDefaults.standard.object(forKey: "rememberScroll") as? Bool == false
      {
        library.clearWindowPosition()
      }
      contentReleased = false
      Cover.setBackground(false, artwork: nil)
      if library.listening { library.wakeControls() }
    }
    updateAudioActivity()
  }

  func releaseClosedWindow() {
    guard mainWindowClosed, !contentReleased, !shuttingDown else { return }
    releaseContent?.cancel()
    releaseContent = nil
    contentReleased = true
    library.deferredBrowser = library.listening
    library.releaseIndexes()
    WaterRenderer.discardCache()
    Cover.setBackground(true, artwork: current?.art)
  }

  private var relaxedClock: Bool {
    mainWindowClosed && !panels.miniVisible && !panels.lyricsVisible && !words.menu
  }

  // Minimized windows, streams and unverified versions keep their playback session.
  private func updateAudioActivity() {
    idleAudio?.cancel()
    idleAudio = nil
    guard !shuttingDown else { return }
    local?.background = relaxedClock
    guard mainWindowClosed, !playing, !waiting, local != nil else { return }
    idleAudio = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(60)) } catch { return }
      guard !Task.isCancelled else { return }
      self?.hibernateAudio()
    }
  }

  @discardableResult func hibernateAudio() -> Bool {
    guard mainWindowClosed, !playing, !waiting, let local, let song = current,
      !song.live, !accepted, !local.hasNext, library.downloads.file(song) == local.url
    else { return false }
    // Keep the current song, artwork, lyrics, queue, counters and sleep timer.
    // toggle() already knows how to resume an unloaded file from its position.
    local.stop()
    self.local = nil
    upcoming = nil
    attempted = false
    idleAudio?.cancel()
    idleAudio = nil
    return true
  }

  var visualsVisible = true {
    didSet { if oldValue != visualsVisible { updatePulseDemand() } }
  }
  var preciseTime: Double {
    if let local { return local.elapsed }
    let time = av.currentTime().seconds
    return local == nil && av.currentItem != nil && time.isFinite ? time : progress.elapsed
  }
  var pulseStyle = PulseStyle.columns {
    didSet { if system { UserDefaults.standard.set(pulseStyle.rawValue, forKey: "pulseStyle") } }
  }
  var showTonearm = true {
    didSet { if system { UserDefaults.standard.set(showTonearm, forKey: "showTonearm") } }
  }
  var showPulse = true {
    didSet {
      updatePulseDemand()
      if system { UserDefaults.standard.set(showPulse, forKey: "showPulse") }
    }
  }
  private(set) var downloadsOnly = Set<String>()
  var queue: [Song] = [] {
    didSet {
      invalidateNext()
      if queue.count < oldValue.count && !downloadsOnly.isEmpty {
        downloadsOnly.formIntersection(queue.map(\.id))
      }
      refreshActiveLine()
      syncSkipCommands()
    }
  }
  @ObservationIgnored private var local: LocalAudio?
  #if DEBUG
    var localAudioLoaded: Bool { local != nil }
  #endif
  @ObservationIgnored private var upcoming: (index: Int, order: PlaybackOrder)?
  @ObservationIgnored private var attempted = false
  private(set) var joinedTracks = 0
  var sound = Sound() {
    didSet {
      if system, let saved = try? JSONEncoder().encode(sound) {
        UserDefaults.standard.set(saved, forKey: "sound")
      }
      if oldValue.transition != sound.transition { invalidateNext() }
      local?.configure(sound)
    }
  }
  private(set) var canSuggestQueue = true
  var index = 0 {
    didSet {
      refreshActiveLine()
      syncSkipCommands()
    }
  }
  var canSkip: Bool { current != nil && queue.count > 1 }
  var playbackStatus: String {
    if failure != nil { return "播放失败" }
    return waiting ? "正在加载" : playing ? "正在播放" : "已暂停"
  }
  private func syncSkipCommands() {
    guard system else { return }
    let center = MPRemoteCommandCenter.shared()
    center.nextTrackCommand.isEnabled = canSkip
    center.previousTrackCommand.isEnabled = canSkip
  }
  var current: Song? { queue.indices.contains(index) ? queue[index] : nil }
  var words = LyricOptions() {
    didSet {
      refreshActiveLine()
      if system {
        UserDefaults.standard.set(try? JSONEncoder().encode(words), forKey: "lyricOptions")
      }
      panels.refresh(self)
    }
  }
  var playing = false {
    didSet {
      if playing != oldValue {
        updatePulseDemand()
        panels.refresh(self)
        updateAudioActivity()
      }
    }
  }
  var waiting = false {
    didSet { if waiting != oldValue { updatePulseDemand() } }
  }
  var loop = LoopMode(rawValue: UserDefaults.standard.integer(forKey: "loop")) ?? .off {
    didSet {
      invalidateNext()
      if system { UserDefaults.standard.set(loop.rawValue, forKey: "loop") }
    }
  }
  var shuffle = UserDefaults.standard.bool(forKey: "shuffle") {
    didSet {
      invalidateNext()
      order.resetShuffle()
      if system { UserDefaults.standard.set(shuffle, forKey: "shuffle") }
    }
  }
  var route = ""
  var prepareOnline = false {
    didSet {
      if !prepareOnline { clearPrefetch() }
      if system { UserDefaults.standard.set(prepareOnline, forKey: "prepareOnline") }
    }
  }
  @ObservationIgnored private var prefetch: Task<Resolution.Stream?, Never>?
  @ObservationIgnored private var requested: Resolution?
  private var usedScript: String?
  private var mediaInfo = ""
  @ObservationIgnored private var primary: Script?
  @ObservationIgnored private var remaining = [Script]()
  @ObservationIgnored private var rejected: Unverified?
  @ObservationIgnored private var buffer: StreamBuffer?
  @ObservationIgnored private var promotion: StreamBuffer?
  @ObservationIgnored var resolveStream: (Resolution) async throws -> Resolution.Stream = {
    try await $0.stream()
  }
  private func trusted(_ request: Resolution) -> Bool {
    guard let primary else { return false }
    return library.allows(request.source, primary: primary)
  }
  var origin: String {
    guard let song = current else { return "暂无播放" }
    if song.local { return "本地文件" }
    if song.live { return "网络电台" }
    if !route.isEmpty && route != "已下载" { return route }
    let platform = song.source == "mg" ? "咪咕" : Provider.platform(of: song).rawValue
    return route == "已下载" || library.downloads.file(song) != nil ? "已下载 · " + platform : platform
  }
  var playbackDetails: [String] {
    let label = route.isEmpty || route == "已下载" ? "来源" : "来源与请求音质"
    var info = [label + " · " + origin]
    if let local {
      info.append(local.formatInfo)
      if sound.equalize { info.append("均衡器已开启") }
      if sound.normalize { info.append("音量均衡已开启") }
    }
    if let rate = av.currentItem?.accessLog()?.events.last?.indicatedBitrate, rate.isFinite,
      rate < 1e10,
      rate > 0
    {
      info.append("媒体标称码率 · " + String(Int(rate / 1000)) + " kbps")
    }
    if !mediaInfo.isEmpty { info.append(mediaInfo) }
    let device = outputs.devices.first { $0.number == outputs.current }?.name
    info.append("输出 · " + (outputs.selected?.name ?? device.map { "跟随系统 · " + $0 } ?? "跟随系统"))
    return info
  }
  var failure: String? {
    didSet { if failure != oldValue { updatePulseDemand() } }
  }
  private struct Unverified {
    let url: URL
    let duration: Double
    let songID: String
    let route: String
  }
  private var candidate: Unverified?
  private var accepted = false
  var alternativeDuration: String? {
    guard let candidate, candidate.songID == current?.id else { return nil }
    return clock(candidate.duration)
  }

  func playUnverified() {
    guard !AppNetwork.shared.offline, let candidate, candidate.songID == current?.id else { return }
    reset()
    route = candidate.route + " · 版本未核实"
    accepted = true
    lyrics = []
    progress.elapsed = 0
    progress.duration = candidate.duration
    waiting = true
    playing = true
    recorded = false
    alternatives = [candidate.url]
    loadNext()
  }

  @ObservationIgnored private var radioStream: RadioStream?
  @ObservationIgnored private var loader: AudioLoader?
  @ObservationIgnored private var lyricTask: Task<Void, Never>?
  @ObservationIgnored private var fallback: Resolution?
  var lyrics = [Line]() {
    didSet {
      hasLyrics = Line.hasLyrics(lyrics)
      refreshActiveLine()
    }
  }

  private(set) var activeLine: Int?
  private func refreshActiveLine() {
    let next = hasLyrics ? Line.active(lyrics, at: progress.elapsed - delay) : nil
    if activeLine != next { activeLine = next }
  }
  private(set) var hasLyrics = false
  private var audibleVolume = 0.65
  func toggleMute() {
    volume = volume == 0 ? audibleVolume : 0
  }
  var volume: Double = 0.65 {
    didSet {
      if volume > 0 {
        audibleVolume = volume
        if system { UserDefaults.standard.set(volume, forKey: "audibleVolume") }
      }
      av.volume = Float(volume)
      local?.volume = Float(volume)
      if system { UserDefaults.standard.set(volume, forKey: "volume") }
    }
  }
  @ObservationIgnored private var av = AVPlayer()
  @ObservationIgnored private var work: Task<Void, Never>?
  @ObservationIgnored private var deadline: Task<Void, Never>?
  @ObservationIgnored private var status: NSKeyValueObservation?
  @ObservationIgnored private var endObserver: NSObjectProtocol?
  @ObservationIgnored private var failObserver: NSObjectProtocol?
  @ObservationIgnored private var periodic: Any?
  @ObservationIgnored private var alternatives = [URL]()
  @ObservationIgnored private var recorded = false
  @ObservationIgnored private var countedPlay = false
  @ObservationIgnored private var prepared = false
  @ObservationIgnored private var coverTask: Task<Void, Never>?
  @ObservationIgnored private var artwork: MPMediaItemArtwork?
  private var order = PlaybackOrder()
  var priority: [Int] { order.priority }
  var rememberQueue = true {
    didSet {
      if system { UserDefaults.standard.set(rememberQueue, forKey: "rememberQueue") }
      if !rememberQueue { library.saveSession(nil) }
    }
  }
  private let system: Bool

  init(_ library: Library, system: Bool = true) {
    self.library = library
    self.system = system
    if system {
      let remembered = UserDefaults.standard.double(forKey: "audibleVolume")
      if remembered > 0 && remembered <= 1 { audibleVolume = remembered }
      if let saved = UserDefaults.standard.object(forKey: "volume") as? Double,
        (0...1).contains(saved)
      {
        volume = saved
        if saved > 0 { audibleVolume = saved }
      }
      pulseStyle =
        UserDefaults.standard.string(forKey: "pulseStyle").flatMap(PulseStyle.init(rawValue:))
        ?? .columns
      showTonearm = UserDefaults.standard.object(forKey: "showTonearm") as? Bool ?? true
      showPulse = UserDefaults.standard.object(forKey: "showPulse") as? Bool ?? true
      sound = Sound.load()
      prepareOnline = UserDefaults.standard.bool(forKey: "prepareOnline")
      if let data = UserDefaults.standard.data(forKey: "lyricOptions"),
        let saved = try? JSONDecoder().decode(LyricOptions.self, from: data)
      {
        words = saved
      }
      rememberQueue = UserDefaults.standard.object(forKey: "rememberQueue") as? Bool ?? true
    }
    if rememberQueue, let session = library.restoreSession() {
      queue = session.songs
      downloadsOnly = session.downloadsOnly ?? []
      index = session.index
      order = session.order
      if shuffle != session.shuffle { order.resetShuffle() }
      canSuggestQueue = false
      if let song = current {
        progress.duration = song.duration
        progress.elapsed = PlaybackSession.position(session.elapsed, for: song)
        countedPlay = session.countedPlay == true
      }
    } else if let last = library.data.last {
      canSuggestQueue = false
      queue = [last]
      progress.duration = last.duration
    }
    av.volume = Float(volume)
    av.isMuted = !system
    progress.onTime = { [weak self] in self?.refreshActiveLine() }
    refreshActiveLine()
    observeTime()
    if system {
      skipErrors = UserDefaults.standard.object(forKey: "skipErrors") as? Bool ?? true
      if let data = UserDefaults.standard.data(forKey: "blockRules"),
        let saved = try? JSONDecoder().decode(BlockRules.self, from: data)
      {
        blocks = saved
      }
      outputs.start(self)
      sync.start(self)
      shortcuts.restore()
      let savedRate = UserDefaults.standard.double(forKey: "speed")
      if Self.speeds.contains(savedRate) { speed = savedRate }
      commands()
      if UserDefaults.standard.bool(forKey: "globalKeys") { enableKeys(true) }
    }
  }

  private(set) var sleepEnd: Date?
  private(set) var stopAfterTrack = false {
    didSet { if oldValue != stopAfterTrack { invalidateNext() } }
  }
  func stopAtTrackEnd() {
    guard current?.live == false else { return }
    setSleep(minutes: nil)
    stopAfterTrack = true
  }
  @ObservationIgnored private var sleepTask: Task<Void, Never>?
  func setSleep(minutes: Int?) {
    stopAfterTrack = false
    sleepTask?.cancel()
    sleepTask = nil
    sleepEnd = nil
    guard let minutes, minutes > 0 && minutes <= 180 else { return }
    sleepEnd = Date().addingTimeInterval(Double(minutes * 60))
    sleepTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(minutes * 60))
      guard !Task.isCancelled, let self else { return }
      self.sleepEnd = nil
      if self.playing { self.toggle() }
    }
  }
  func append(_ songs: [Song]) {
    guard !songs.isEmpty else { return }
    canSuggestQueue = false
    if queue.isEmpty {
      index = 0
      progress.duration = songs[0].duration
    }
    queue.append(contentsOf: songs)
  }
  func prepareForUpgrade() {
    saveQueue()
    library.flush()
  }
  private func saveQueue() {
    guard rememberQueue, !canSuggestQueue else { return }
    library.saveSession(
      PlaybackSession(
        songs: queue, index: index,
        elapsed: accepted ? 0 : progress.elapsed, order: order, shuffle: shuffle,
        countedPlay: countedPlay && !accepted, downloadsOnly: downloadsOnly))
  }
  private func observeTime() {
    periodic = av.addPeriodicTimeObserver(
      forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
    ) { [weak self, weak av] time in
      Task { @MainActor in if let self, av === self.av { self.tick(time.seconds) } }
    }
  }
  func shutdown() {
    shuttingDown = true
    releaseContent?.cancel()
    if system && !library.downloads.jobs.isEmpty { library.downloads.pauseAll() }
    outputs.stop()
    sync.stop()
    shortcuts.stop()
    saveQueue()
    setSleep(minutes: nil)
    reset()
    if let periodic {
      av.removeTimeObserver(periodic)
      self.periodic = nil
    }
    library.flush()
  }
  private(set) var previousQueue: PlaybackSession?
  private func rememberPrevious() {
    if current != nil {
      previousQueue = PlaybackSession(
        songs: queue, index: index, elapsed: progress.elapsed, order: order, shuffle: shuffle,
        countedPlay: countedPlay, downloadsOnly: downloadsOnly)
    }
  }
  func restorePrevious() {
    guard let saved = previousQueue else { return }
    previousQueue = nil
    reset()
    queue = saved.songs
    downloadsOnly = saved.downloadsOnly ?? []
    shuffle = saved.shuffle
    order = saved.order
    countedPlay = saved.countedPlay ?? false
    start(saved.index, from: saved.elapsed, resuming: true)
  }
  func onlyCurrent() {
    guard let current else { return }
    rememberPrevious()
    queue = [current]
    index = 0
    order = PlaybackOrder()
  }
  var nextPositions: [Int] {
    guard current != nil, !stopAfterTrack else { return [] }
    var plan = order
    var cursor = index
    var positions = [Int]()
    for _ in 0..<queue.count {
      if positions.count == 100 || (loop == .one && plan.priority.isEmpty) { break }
      guard
        let i = plan.next(from: cursor, count: queue.count, shuffle: shuffle, wrap: loop == .all),
        i != index, !positions.contains(i)
      else { break }
      if !blocks.blocks(queue[i])
        && (!AppNetwork.shared.offline || library.downloads.file(queue[i]) != nil)
      {
        positions.append(i)
      }
      cursor = i
    }
    return positions
  }
  func insert(_ input: [Song], before target: Int, after: Bool = false, fromDownloads: Bool = false)
  {
    let songs = fromDownloads ? library.downloads.playable(input) : input
    let slots = nextPositions
    guard !songs.isEmpty, let position = slots.firstIndex(of: target) else { return }
    rememberPrevious()
    let insertAt = queue.count
    if after {
      queue.append(contentsOf: songs)
      order.schedule(Array(insertAt..<queue.count), before: -1, in: slots, at: position + 1)
    } else if shuffle || loop == .one {
      queue.append(contentsOf: songs)
      order.schedule(Array(insertAt..<queue.count), before: target, in: slots, at: position)
    } else {
      // Preserve the playing occurrence when the queue wraps around.
      var items = queue
      items.insert(contentsOf: songs, at: target)
      for _ in songs { order.insert(at: target) }
      if target <= index { index += songs.count }
      if priority.contains(target + songs.count) {
        order.schedule(
          Array(target..<(target + songs.count)), before: target + songs.count, in: [], at: 0)
      }
      queue = items
    }
    if fromDownloads { downloadsOnly.formUnion(songs.map(\.id)) }
  }
  func reorder(_ from: Int, before target: Int, after: Bool = false) {
    let slots = nextPositions
    guard let a = slots.firstIndex(of: from), let b = slots.firstIndex(of: target), a != b else {
      return
    }
    rememberPrevious()
    var items = slots.map { queue[$0] }
    let moved = items.remove(at: a)
    items.insert(moved, at: b + (after ? 1 : 0) - (a < b ? 1 : 0))
    var updated = queue
    for (slot, song) in zip(slots, items) { updated[slot] = song }
    queue = updated
  }
  func jump(to moment: Moment) {
    playlistID = nil
    rememberPrevious()
    canSuggestQueue = false
    downloadsOnly = []
    queue = [moment.song]
    order = PlaybackOrder()
    start(0, from: moment.time)
  }
  @ObservationIgnored private var playlistID: String?
  func playDownloads(_ songs: [Song], at position: Int? = nil) {
    let playable = library.downloads.playable(songs)
    let target = position.flatMap { songs.indices.contains($0) ? songs[$0].id : nil }
    guard !playable.isEmpty,
      let offset = position == nil ? 0 : playable.firstIndex(where: { $0.id == target })
    else {
      library.notice = "下载文件不可用，请在歌曲菜单中重新定位文件或重新下载。"
      return
    }
    play(playable, at: offset, requireDownload: true)
  }
  func play(
    _ songs: [Song], at position: Int = 0, playlistID: String? = nil, requireDownload: Bool = false
  ) {
    guard songs.indices.contains(position) else { return }
    self.playlistID = playlistID
    canSuggestQueue = false
    if songs != queue { rememberPrevious() }
    queue = songs
    downloadsOnly = requireDownload ? Set(songs.map(\.id)) : []
    order = PlaybackOrder()
    start(position)
  }
  func select(_ position: Int) {
    guard queue.indices.contains(position) else { return }
    if position == index {
      if !playing && !waiting { toggle() }
      return
    }
    canSuggestQueue = false
    order = PlaybackOrder()
    start(position)
  }
  func queueSelection(_ songs: [Song], next: Bool, fromDownloads: Bool) {
    let items = fromDownloads ? library.downloads.playable(songs) : songs
    guard !items.isEmpty else {
      library.notice = "下载文件不可用，请重新定位文件或重新下载。"
      return
    }
    if next && !queue.isEmpty {
      for item in items { enqueue(item) }
    } else {
      append(items)
    }
    if fromDownloads { downloadsOnly.formUnion(items.map(\.id)) }
  }
  func enqueue(_ song: Song) {
    if queue.isEmpty {
      append([song])
      return
    }
    canSuggestQueue = false
    let destination = order.insertNext(after: index)
    if destination <= index { index += 1 }
    queue.insert(song, at: destination)
  }
  func prioritize(_ position: Int) {
    guard queue.indices.contains(position), position != index, !priority.contains(position) else {
      return
    }
    let song = queue[position]
    let savedOnly = downloadsOnly.contains(song.id)
    remove(at: position)
    enqueue(song)
    if savedOnly { downloadsOnly.insert(song.id) }
  }
  func playAlternative(_ song: Song) {
    guard current != nil else { return }
    let target = index + 1
    if !queue.indices.contains(target) || queue[target].id != song.id {
      order.insert(at: target)
      queue.insert(song, at: target)
    }
    order.consume(target)
    start(target)
  }
  func remove(at position: Int) {
    guard queue.indices.contains(position) else { return }
    if queue.count == 1 {
      clearQueue()
      return
    }
    canSuggestQueue = false
    order.remove(position)
    queue.remove(at: position)
    if position < index {
      index -= 1
    } else if position == index {
      countedPlay = false
      stopAfterTrack = false
      index = min(index, queue.count - 1)
      order.consume(index)
      if playing {
        start(index)
      } else {
        reset()
        lyrics = []
        progress.elapsed = 0
        progress.duration = current?.duration ?? 0
        syncSystem()
      }
    }
  }

  func clearQueue() {
    playlistID = nil
    rememberPrevious()
    countedPlay = false
    canSuggestQueue = false
    stopAfterTrack = false
    reset()
    order = PlaybackOrder()
    queue = []
    index = 0
    lyrics = []
    progress.elapsed = 0
    progress.duration = 0
    library.data.last = nil
    saveQueue()
    if system { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil }
  }

  private func reset(retrying: Bool = false) {
    idleAudio?.cancel()
    idleAudio = nil
    if !retrying {
      primary = nil
      remaining = []
      rejected = nil
    }
    mediaInfo = ""
    promotion?.cancel()
    promotion = nil
    clearPrefetch()
    local?.stop()
    local = nil
    upcoming = nil
    attempted = false
    prepared = false
    work?.cancel()
    coverTask?.cancel()
    artwork = nil
    deadline?.cancel()
    status = nil
    if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    if let failObserver { NotificationCenter.default.removeObserver(failObserver) }
    endObserver = nil
    failObserver = nil
    av.pause()
    av.replaceCurrentItem(with: nil)
    loader?.stop()
    loader = nil
    radioStream?.stop()
    radioStream = nil
    playing = false
    waiting = false
    alternatives = []
    lyricTask?.cancel()
    lyricTask = nil
    fallback = nil
    route = ""
    if let failure, library.notice == failure { library.notice = nil }
    failure = nil
    candidate = nil
    accepted = false
  }
  @ObservationIgnored private var mixTask: Task<Void, Never>?
  private func clearPrefetch() {
    mixTask?.cancel()
    mixTask = nil
    buffer?.cancel()
    buffer = nil
    av.volume = Float(volume)
    prefetch?.cancel()
    prefetch = nil
    requested = nil
  }
  private func prepareAddress() {
    if let request = requested, let buffer {
      guard library.allows(request.source, primary: request.source),
        request.quality == library.quality,
        request.network == AppNetwork.shared.route, request.matchCatalogs == library.matchCatalogs,
        nextPositions.first.map({ queue[$0] == request.song }) == true
      else {
        clearPrefetch()
        return
      }
      if local == nil, sound.transition == .overlap, playing, !waiting, current != request.song,
        shuffle || current?.precedes(request.song) != true
      {
        if mixTask == nil, progress.duration - progress.elapsed <= sound.seconds + 0.5 {
          mixTask = Task { [weak self, weak buffer] in
            while !Task.isCancelled, let self, let buffer, self.buffer === buffer, self.playing {
              guard self.library.allows(request.source, primary: request.source),
                request.network == AppNetwork.shared.route
              else {
                self.clearPrefetch()
                return
              }
              buffer.blend(
                outgoing: self.av, seconds: self.sound.seconds, volume: Float(self.volume),
                speed: Float(self.speed), remaining: self.progress.duration - self.preciseTime)
              try? await Task.sleep(for: .milliseconds(32))
            }
          }
        }
      }
      return
    }
    guard prepareOnline, prefetch == nil, playing, !waiting, !stopAfterTrack,
      !AppNetwork.shared.offline,
      current?.live == false, progress.duration > 12, progress.duration - progress.elapsed <= 10,
      let script = library.active, let i = nextPositions.first,
      !(loop == .one && priority.isEmpty), queue[i].needsSource,
      !downloadsOnly.contains(queue[i].id), library.downloads.file(queue[i]) == nil
    else { return }
    let request = Resolution(
      source: script, song: queue[i], quality: library.quality, network: AppNetwork.shared.route,
      matchCatalogs: library.matchCatalogs)
    requested = request
    prefetch = Task { [weak self] in
      guard let self, let stream = try? await self.resolveStream(request), !Task.isCancelled,
        self.library.allows(script, primary: script), request.network == AppNetwork.shared.route
      else { return nil }
      guard self.requested?.song == request.song else { return stream }
      self.buffer = StreamBuffer(
        stream.url, device: self.outputs.selected?.id, muted: !self.system,
        expected: request.song.duration)
      return stream
    }
  }
  private func resolve(_ resolver: Resolution, prepared: Task<Resolution.Stream?, Never>? = nil)
    async throws -> URL
  {
    let stream: Resolution.Stream
    if let prepared,
      let ready = await withTaskCancellationHandler(
        operation: { await prepared.value }, onCancel: { prepared.cancel() })
    {
      stream = ready
    } else {
      try Task.checkCancellation()
      guard trusted(resolver) else { throw Problem("音源配置已更改。") }
      stream = try await resolveStream(resolver)
    }
    try Task.checkCancellation()
    guard trusted(resolver) else { throw Problem("音源配置已更改。") }
    route = stream.route
    usedScript = resolver.source.id
    library.capabilities[resolver.source.id] = stream.support
    library.sourceStatus[resolver.source.id] = "已取得地址"
    library.report(route, "取址", "成功")
    // Lyrics must never delay playback. Reset cancels this task on retry or track change.
    let session = AppNetwork.shared.session
    lyricTask = Task {
      guard
        let text = await Catalog.onlineLyrics(
          resolver.song, provider: stream.lyricProvider, session: session),
        !Task.isCancelled
      else { return }
      lyrics = Line.parse(text)
    }
    fallback = stream.retry
    return stream.url
  }

  private func start(
    _ position: Int, from elapsed: Double = 0, resuming: Bool = false, automatic: Bool = false
  ) {
    guard queue.indices.contains(position) else { return }
    canSuggestQueue = false
    automaticStart = automatic
    var incoming: StreamBuffer?
    var warmed: Task<Resolution.Stream?, Never>?
    if automatic, prepareOnline, let requested, requested.song == queue[position],
      requested.source.id == library.activeID, requested.source.script == library.active?.script,
      requested.quality == library.quality, requested.network == AppNetwork.shared.route,
      requested.matchCatalogs == library.matchCatalogs,
      library.downloads.file(queue[position]) == nil, !AppNetwork.shared.offline
    {
      incoming = buffer
      buffer = nil
      warmed = prefetch
      prefetch = nil
    }
    if !automatic { failures = 0 }
    if !resuming {
      stopAfterTrack = false
      countedPlay = false
    }
    reset()
    promotion = incoming
    usedScript = nil
    index = position
    if let downloaded = library.downloads.record(queue[position].id), downloaded.available,
      downloaded.song.art.hasPrefix("/"),
      FileManager.default.fileExists(atPath: downloaded.song.art)
    {
      queue[position].art = downloaded.song.art
    }
    let song = queue[position]
    progress.elapsed = PlaybackSession.position(elapsed, for: song)
    progress.duration = song.duration
    recorded = false
    lyrics = []
    guard checkOutput() else { return }
    waiting = true
    playing = true
    work = Task {
      do {
        try Task.checkCancellation()
        let urls: [URL]
        let offline = library.downloads.file(song)
        if downloadsOnly.contains(song.id) && offline == nil {
          throw Problem("下载文件不可用，请重新定位文件或重新下载。")
        }
        if AppNetwork.shared.offline && offline == nil { throw Problem("当前为离线播放，这首歌尚未下载。") }
        if !song.local, let offline {
          route = "已下载"
          urls = [offline]
        } else if song.needsSource {
          guard let source = library.active else {
            reset()
            if automaticStart && skipErrors {
              fail("缺少可用音源。")
              return
            }
            UsageCounts.shared.use(.play, success: false)
            library.guide.open(.required, requested: song)
            syncSystem()
            return
          }
          primary = source
          remaining = library.fallbackSources(after: source)
          let url = try await resolveAvailable(
            Resolution(
              source: source, song: song, quality: library.quality,
              matchCatalogs: library.matchCatalogs), warmed: warmed)
          urls = [url]
        } else {
          urls = try await Catalog.streams(song)
        }
        try Task.checkCancellation()
        alternatives = urls
        loadNext()
        if let file = offline?.deletingPathExtension().appendingPathExtension("lrc") {
          let text = await Task.detached { try? String(contentsOf: file, encoding: .utf8) }.value
          if !Task.isCancelled { lyrics = Line.parse(text ?? "") }
        }
      } catch {
        if !Task.isCancelled { fail(error.localizedDescription) }
      }
    }
  }
  private func nextResolver() -> Resolution? {
    guard let song = current, let primary else { return nil }
    while !remaining.isEmpty {
      let script = remaining.removeFirst()
      if library.allows(script, primary: primary) {
        return Resolution(
          source: script, song: song, quality: library.quality, matchCatalogs: library.matchCatalogs
        )
      }
    }
    return nil
  }
  private func resolveAvailable(_ first: Resolution, warmed: Task<Resolution.Stream?, Never>? = nil)
    async throws -> URL
  {
    var attempt: Resolution? = first
    var last: Error = Problem("音源配置已更改，请重试。")
    while let request = attempt {
      try Task.checkCancellation()
      if trusted(request) {
        route = request.source.name
        usedScript = nil
        do {
          return try await resolve(
            request, prepared: request.source.id == primary?.id ? warmed : nil)
        } catch {
          try Task.checkCancellation()
          if trusted(request) {
            library.sourceStatus[request.source.id] = "取址失败"
            library.report(
              route, error is URLError || error.localizedDescription.contains("网络") ? "网络" : "取址",
              PlaybackAttempt.reason(error))
          }
          last = error
        }
      }
      attempt = nextResolver()
    }
    throw last
  }
  private func loadNext(mismatch: Unverified? = nil) {
    guard checkOutput() else { return }
    if let mismatch { rejected = mismatch }
    if av.currentItem != nil {
      library.report(origin, recorded ? "播放中断" : "起播", mismatch == nil ? "失败" : "时长不符")
      if let id = usedScript, library.scripts.contains(where: { $0.id == id }) {
        library.sourceStatus[id] = "起播失败"
      }
    }
    if alternatives.isEmpty, !recorded, !accepted,
      let resolver = (fallback.flatMap { trusted($0) ? $0 : nil } ?? nextResolver())
    {
      reset(retrying: true)
      waiting = true
      playing = true
      work = Task {
        do {
          let url = try await resolveAvailable(resolver)
          try Task.checkCancellation()
          alternatives = [url]
          loadNext()
        } catch {
          if !Task.isCancelled {
            if let rejected { offer(rejected) } else { fail(error.localizedDescription) }
          }
        }
      }
      return
    }
    guard !alternatives.isEmpty else {
      if let rejected {
        offer(rejected)
        return
      }
      if let message = loader?.failure {
        fail("音频加载失败。" + message)
        return
      }
      if route == "已下载" {
        fail("无法播放下载文件，请检查文件或重新下载。")
      } else {
        fail(current?.local == true ? "无法播放文件，请确认文件仍在原位置且格式受支持。" : "这条音频暂时无法播放，请重试或切换音源。")
      }
      return
    }
    let url = alternatives.removeFirst()
    status = nil
    av.replaceCurrentItem(with: nil)
    if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    if let failObserver { NotificationCenter.default.removeObserver(failObserver) }
    deadline?.cancel()
    loader?.stop()
    loader = nil
    radioStream?.stop()
    radioStream = nil
    pulse = PlaybackPulse(demand: pulseDemand)
    if url.isFileURL, let song = current, !song.live, let file = LocalAudio.read(url),
      !song.needsSource
        || Self.matchesDuration(
          Double(file.length) / file.processingFormat.sampleRate, expected: song.duration),
      let audio = try? LocalAudio(
        file, sound: sound, volume: Float(volume), device: outputs.selected?.number,
        speed: speed, pulse: pulse, muted: !system)
    {
      audio.background = relaxedClock
      local = audio
      progress.duration = audio.duration
      if progress.elapsed >= audio.duration { progress.elapsed = 0 }
      audio.onInterrupted = { [weak self, weak audio] in
        guard let self, let audio, self.local === audio else { return }
        self.reset()
        self.syncSystem()
        self.library.notice = "音频输出已更改，按播放键从原位置继续。"
      }
      audio.onTick = { [weak self, weak audio] seconds in
        guard let self, let audio, self.local === audio, self.playing else { return }
        audio.background = self.relaxedClock
        self.progress.elapsed = seconds
        self.prepareAddress()
        if !self.recorded, seconds > 0, let current = self.current { self.record(current) }
        if audio.duration - seconds < (self.sound.transition == .overlap ? self.sound.seconds : 2) {
          self.prepareNext(audio)
        }
      }
      audio.onEnd = { [weak self, weak audio] joined in
        guard let self, let audio, self.local === audio else { return }
        if joined, let next = self.upcoming {
          self.didJoin(next.index, order: next.order, audio: audio)
        } else {
          self.next(automatic: true)
        }
      }
      waiting = false
      audio.start(at: progress.elapsed, playing: true)
      return
    }
    if let ready = promotion, ready.url == url, let item = ready.player.currentItem,
      item.status == .readyToPlay
    {
      promotion = nil
      if let periodic { av.removeTimeObserver(periodic) }
      av = ready.player
      av.volume = Float(volume)
      loader = ready.loader
      observeTime()
      install(item, remote: url)
      return
    }
    promotion?.cancel()
    promotion = nil
    let network = AppNetwork.shared.route
    if url.isFileURL || network.mode == .system {
      install(AVPlayerItem(url: url), remote: url.isFileURL ? nil : url)
    } else if current?.live == true {
      do {
        let stream = try RadioStream(station: url, route: network)
        radioStream = stream
        stream.start { [weak self, weak stream] local in
          guard let self, let stream, self.radioStream === stream else { return }
          if let local {
            self.install(AVPlayerItem(url: local))
          } else {
            self.fail("无法建立本机电台连接，请检查网络设置。")
          }
        }
      } catch { fail("无法建立本机电台连接。") }
    } else {
      let audio = AudioLoader(url: url, route: network)
      loader = audio
      install(AVPlayerItem(asset: audio.asset), remote: url)
    }
  }

  private func invalidateNext() {
    clearPrefetch()
    attempted = false
    upcoming = nil
    if let local, local.hasNext { local.start(at: progress.elapsed, playing: playing) }
  }
  private func prepareNext(_ audio: LocalAudio) {
    guard !attempted, !stopAfterTrack,
      sound.transition == .continuous || sound.transition == .overlap
    else { return }
    attempted = true
    var plan = order
    let target =
      loop == .one && priority.isEmpty
      ? index : plan.next(from: index, count: queue.count, shuffle: shuffle, wrap: loop != .off)
    guard let i = target, queue.indices.contains(i), !blocks.blocks(queue[i]),
      let url = library.downloads.file(queue[i]),
      let file = LocalAudio.read(url)
    else { return }
    let sameAlbum = !shuffle && current?.precedes(queue[i]) == true
    guard audio.append(file, crossfade: sound.transition == .overlap && !sameAlbum && i != index)
    else { return }
    upcoming = (i, plan)
  }
  private func didJoin(_ position: Int, order next: PlaybackOrder, audio: LocalAudio) {
    pulse.reset()
    work?.cancel()
    coverTask?.cancel()
    artwork = nil
    fallback = nil
    order = next
    attempted = false
    upcoming = nil
    index = position
    joinedTracks += 1
    countedPlay = false
    lyrics = []
    route = ""
    progress.duration = audio.duration
    progress.elapsed = audio.elapsed
    let song = queue[position]
    record(song)
    if !song.local { route = "已下载" }
    if let lrc = library.downloads.file(song)?.deletingPathExtension().appendingPathExtension("lrc")
    {
      work = Task {
        let text = await Task.detached { try? String(contentsOf: lrc, encoding: .utf8) }.value
        if !Task.isCancelled { lyrics = Line.parse(text ?? "") }
      }
    }
  }
  nonisolated static func matchesDuration(_ seconds: Double, expected: Double) -> Bool {
    guard seconds.isFinite, seconds > 0, expected > 0 else { return true }
    return abs(seconds - expected) <= max(5, expected * 0.02)
  }

  private func offer(_ audio: Unverified) {
    fail(
      "音源返回的音频为 " + clock(audio.duration) + "，歌单标注为 " + clock(current?.duration ?? 0)
        + "。可能是其他版本或试听片段。")
    candidate = audio
  }

  private func install(_ item: AVPlayerItem, remote: URL? = nil) {
    prepared = false
    guard checkOutput() else { return }
    av.audioOutputDeviceUniqueID = outputs.selected?.id
    if current?.live != true { item.audioTimePitchAlgorithm = .timeDomain }
    if av.currentItem !== item { av.replaceCurrentItem(with: item) }
    Task { [weak self, weak item] in
      guard let item, let track = try? await item.asset.loadTracks(withMediaType: .audio).first,
        let format = try? await track.load(.formatDescriptions).first,
        let stream = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
        stream.mSampleRate.isFinite, stream.mSampleRate > 0, stream.mSampleRate < 1e7,
        let self, self.av.currentItem === item
      else { return }
      let code = withUnsafeBytes(of: stream.mFormatID.bigEndian) {
        String(decoding: $0, as: UTF8.self)
      }
      self.mediaInfo = "\(code) · \(Int(stream.mSampleRate)) Hz · \(stream.mChannelsPerFrame) 声道"
    }
    status = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      Task { @MainActor in
        guard let self, self.av.currentItem === item else { return }
        if item.status == .failed {
          self.loadNext()
          return
        }
        guard item.status == .readyToPlay, self.playing, !self.prepared,
          let song = self.current
        else { return }
        let duration = item.duration.seconds
        if song.needsSource && !self.accepted
          && !Self.matchesDuration(duration, expected: song.duration)
        {
          let mismatch = remote.map {
            Unverified(url: $0, duration: duration, songID: song.id, route: self.route)
          }
          self.loadNext(mismatch: mismatch)
          return
        }
        if !song.live { self.pulse.observe(item) }
        if !song.live, self.progress.elapsed > 0 {
          if duration.isFinite && self.progress.elapsed >= duration {
            self.progress.elapsed = 0
          } else {
            self.av.seek(to: CMTime(seconds: self.progress.elapsed, preferredTimescale: 600))
          }
        }
        self.prepared = true
        self.av.rate = Float(self.playbackRate)
      }
    }
    endObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.av.currentItem === item else { return }
        self.next(automatic: true)
      }
    }
    failObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in if self?.av.currentItem === item { self?.loadNext() } }
    }
    deadline?.cancel()
    deadline = Task {
      try? await Task.sleep(for: .seconds(18))
      if !Task.isCancelled && waiting && playing && av.currentItem === item { loadNext() }
    }
  }
  private func tick(_ seconds: Double) {
    guard playing, prepared, let item = av.currentItem, item.status == .readyToPlay,
      let song = current
    else {
      return
    }
    if seconds.isFinite { progress.elapsed = max(0, seconds) }
    if !song.live {
      let duration = item.duration.seconds
      if duration.isFinite, duration != progress.duration { progress.duration = duration }
    }
    let buffering = av.timeControlStatus == .waitingToPlayAtSpecifiedRate
    if waiting != buffering { waiting = buffering }
    prepareAddress()
    if !recorded && av.timeControlStatus == .playing && seconds > 0 {
      record(song)
    }
  }
  private func record(_ song: Song) {
    library.report(origin, "起播", accepted ? "播放未核实版本" : "成功")
    if let id = usedScript, !accepted, let primary,
      let source = library.scripts.first(where: { $0.id == id }),
      library.allows(source, primary: primary)
    {
      library.sourceStatus[id] = "最近播放成功"
      library.successes[id] = Date()
    }
    remaining = []
    rejected = nil
    if !countedPlay { UsageCounts.shared.use(.play, success: true) }
    recorded = true
    if !library.listening && !mainWindowClosed { library.guide.offer(.playback) }
    failures = 0
    fallback = nil
    if !accepted {
      let sourceList = playlistID.flatMap { id in library.data.lists.first { $0.id == id } }
      library.record(
        song, newPlay: !countedPlay,
        playlistID: sourceList.flatMap { library.contains(song, in: $0) ? $0.id : nil })
      countedPlay = !song.live
    }
    syncSystem()
    if system {
      coverTask = Task {
        let image = await Cover.load(song.art)
        guard let image, !Task.isCancelled, current?.id == song.id else { return }
        artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        syncSystem()
      }
    }
  }
  private func fail(_ text: String) {
    if !recorded { UsageCounts.shared.use(.play, success: false) }
    reset()
    if automaticStart && skipErrors && !stopAfterTrack {
      failures += 1
      if failures < 3, let nextIndex = advance(automatic: true), nextIndex != index {
        start(nextIndex, automatic: true)
        return
      }
    }
    if let id = usedScript, library.scripts.contains(where: { $0.id == id }) {
      library.sourceStatus[id] = "最近播放失败"
    }
    failure = failures >= 3 ? "连续三首无法播放，已暂停。" + text : text
    library.notice = failure
    syncSystem()
  }
  private var playbackControl: (icon: String, label: String) {
    if !playing { return ("play.fill", "播放") }
    if waiting { return ("stop.fill", "取消加载") }
    if current?.live == true { return ("stop.fill", "停止直播") }
    return ("pause.fill", "暂停")
  }
  var playIcon: String { playbackControl.icon }
  var playAction: String { playbackControl.label }
  var shuffleAction: String { shuffle ? "关闭随机播放" : "开启随机播放" }
  var speedLabel: String { String(format: "%g×", speed) }
  var listeningSpeedIndicator: String? { playbackRate == 1 ? nil : speedLabel }
  var listeningOptionsHint: String {
    var parts = ["播放选项"]
    if let rate = listeningSpeedIndicator { parts.append(rate) }
    if sleepActive { parts.append(sleepHint) }
    return parts.joined(separator: " · ")
  }
  var sleepActive: Bool { sleepEnd != nil || stopAfterTrack }
  var sleepHint: String {
    if stopAfterTrack { return "定时停止 · 播完这首停止" }
    guard let sleepEnd else { return "定时停止播放" }
    return "定时停止 · " + sleepEnd.formatted(date: .omitted, time: .shortened)
  }
  func toggle() {
    if playing { clearPrefetch() }
    if let local {
      if playing {
        let position = local.elapsed
        local.pause()
        if position.isFinite && position > 0 { progress.elapsed = position }
        playing = false
      } else {
        playing = true
        local.resume()
      }
    } else if playing {
      if waiting || current?.live == true {
        reset()
      } else {
        let position = av.currentTime().seconds
        av.pause()
        if position.isFinite && position > 0 { progress.elapsed = position }
        playing = false
      }
    } else if av.currentItem == nil {
      start(index, from: progress.elapsed, resuming: true)
    } else {
      av.rate = Float(playbackRate)
      playing = true
    }
    syncSystem()
  }
  func enterOffline() {
    clearPrefetch()
    candidate = nil
    if let song = current, !song.local, local == nil, playing || waiting || av.currentItem != nil {
      reset()
      syncSystem()
    }
  }
  func advance(automatic: Bool) -> Int? {
    var cursor = index
    for _ in 0..<queue.count {
      guard
        let target = order.next(
          from: cursor, count: queue.count, shuffle: shuffle, wrap: !automatic || loop != .off)
      else { return nil }
      if !blocks.blocks(queue[target])
        && (!AppNetwork.shared.offline || library.downloads.file(queue[target]) != nil)
      {
        return target
      }
      cursor = target
    }
    return nil
  }
  func next(automatic: Bool = false) {
    guard automatic ? !queue.isEmpty : canSkip else { return }
    if !automatic, recorded, playing, progress.elapsed < 15, let current {
      library.markSkipped(current)
    }
    if automatic && stopAfterTrack {
      stopAfterTrack = false
      reset()
      countedPlay = false
      progress.elapsed = 0
      syncSystem()
      return
    }
    if automatic && loop == .one && priority.isEmpty && current.map(blocks.blocks) == false {
      start(index, automatic: true)
      return
    }
    if let position = advance(automatic: automatic) {
      start(position, automatic: automatic)
    } else {
      reset()
      countedPlay = false
      progress.elapsed = 0
      syncSystem()
    }
  }
  func previous() {
    guard canSkip else { return }
    let target = order.previous(from: index, count: queue.count, shuffle: shuffle)
    if target != index { start(target) }
  }
  var canSeek: Bool {
    current?.live == false && progress.duration.isFinite && progress.duration > 0
  }
  enum Skip: Double {
    case backward = -10
    case forward = 10
  }
  func skip(_ direction: Skip) {
    let target = min(progress.duration, max(0, progress.elapsed + direction.rawValue))
    if target != progress.elapsed { seek(target) }
  }
  func seek(_ value: Double) {
    guard canSeek, value.isFinite else { return }
    pulse.reset()
    canSuggestQueue = false
    clearPrefetch()
    progress.elapsed = min(progress.duration, max(0, value))
    if let local {
      upcoming = nil
      attempted = false
      local.start(at: progress.elapsed, playing: playing)
    } else if av.currentItem?.status == .readyToPlay {
      av.seek(to: CMTime(seconds: progress.elapsed, preferredTimescale: 600))
    }
    syncSystem()
  }
  private func commands() {
    let cc = MPRemoteCommandCenter.shared()
    func bind(_ cmd: MPRemoteCommand, _ action: @escaping @MainActor (Player) -> Void) {
      cmd.isEnabled = true
      cmd.addTarget { [weak self] _ in
        Task { @MainActor in if let self { action(self) } }
        return .success
      }
    }
    bind(cc.togglePlayPauseCommand) { $0.toggle() }
    bind(cc.playCommand) { if !$0.playing { $0.toggle() } }
    bind(cc.pauseCommand) { if $0.playing { $0.toggle() } }
    bind(cc.nextTrackCommand) { $0.next() }
    bind(cc.previousTrackCommand) { $0.previous() }
    syncSkipCommands()
  }
  private func syncSystem() {
    guard system, let song = current else { return }
    let info = MPNowPlayingInfoCenter.default()
    var fields: Fields = [
      MPMediaItemPropertyTitle: song.name, MPMediaItemPropertyArtist: song.artist,
      MPMediaItemPropertyAlbumTitle: song.album, MPNowPlayingInfoPropertyIsLiveStream: song.live,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: progress.elapsed,
      MPNowPlayingInfoPropertyPlaybackRate: playing ? playbackRate : 0.0,
    ]
    if !song.live { fields[MPMediaItemPropertyPlaybackDuration] = progress.duration }
    if let artwork { fields[MPMediaItemPropertyArtwork] = artwork }
    info.nowPlayingInfo = fields
    info.playbackState = playing ? .playing : .paused
  }
}
