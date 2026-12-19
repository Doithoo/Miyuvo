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
  static func parse(_ text: String) -> [Line] {
    var lines = [Double: [String]]()
    var offset = 0.0
    for raw in text.components(separatedBy: .newlines) {
      var rest = raw.trimmingCharacters(in: .whitespaces)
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
      Line(id: i, time: max(0, t - offset), text: lines[t, default: []].joined(separator: "\n"))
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
  var elapsed: Double = 0
  var duration: Double = 0
}

@MainActor @Observable final class Player {
  let library: Library
  let sync = LibrarySync()
  func resumeShared(_ position: SharedPosition) {
    guard position.track.valid else { return }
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
  private(set) var pulse = PlaybackPulse()
  var showPulse = true {
    didSet {
      pulse.reset(enabled: showPulse)
      if system { UserDefaults.standard.set(showPulse, forKey: "showPulse") }
    }
  }
  var queue: [Song] = [] { didSet { invalidateNext() } }
  @ObservationIgnored private var local: LocalAudio?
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
  var index = 0
  var current: Song? { queue.indices.contains(index) ? queue[index] : nil }
  var words = LyricOptions() {
    didSet {
      if system {
        UserDefaults.standard.set(try? JSONEncoder().encode(words), forKey: "lyricOptions")
      }
      panels.refresh(self)
    }
  }
  var playing = false { didSet { if playing != oldValue { panels.refresh(self) } } }
  var waiting = false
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
  var failure: String?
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
    guard let candidate, candidate.songID == current?.id else { return }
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
  @ObservationIgnored private var localPlayback: PlaybackFile?
  @ObservationIgnored private var fallback: Resolution?
  var lyrics = [Line]()
  var volume: Double = UserDefaults.standard.object(forKey: "volume") as? Double ?? 0.65 {
    didSet {
      av.volume = Float(volume)
      local?.volume = Float(volume)
      if system { UserDefaults.standard.set(volume, forKey: "volume") }
    }
  }
  @ObservationIgnored private let av = AVPlayer()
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
      showPulse = UserDefaults.standard.object(forKey: "showPulse") as? Bool ?? true
      sound = Sound.load()
      if let data = UserDefaults.standard.data(forKey: "lyricOptions"),
        let saved = try? JSONDecoder().decode(LyricOptions.self, from: data)
      {
        words = saved
      }
      rememberQueue = UserDefaults.standard.object(forKey: "rememberQueue") as? Bool ?? true
    }
    if rememberQueue, let session = library.restoreSession() {
      queue = session.songs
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
    periodic = av.addPeriodicTimeObserver(
      forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
    ) { [weak self] time in
      Task { @MainActor in self?.tick(time.seconds) }
    }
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
        countedPlay: countedPlay && !accepted))
  }
  func shutdown() {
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
  func play(_ songs: [Song], at position: Int = 0) {
    guard songs.indices.contains(position) else { return }
    canSuggestQueue = false
    queue = songs
    order = PlaybackOrder()
    start(position)
  }
  func select(_ position: Int) {
    guard queue.indices.contains(position) else { return }
    if position == index {
      toggle()
      return
    }
    canSuggestQueue = false
    order = PlaybackOrder()
    start(position)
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
    remove(at: position)
    enqueue(song)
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

  private func reset() {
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
    localPlayback = nil
    fallback = nil
    route = ""
    failure = nil
    candidate = nil
    accepted = false
  }
  private func resolve(_ resolver: Resolution) async throws -> URL {
    let stream = try await resolver.stream()
    try Task.checkCancellation()
    route = stream.route
    fallback = stream.retry
    return stream.url
  }

  private func start(
    _ position: Int, from elapsed: Double = 0, resuming: Bool = false, automatic: Bool = false
  ) {
    guard queue.indices.contains(position) else { return }
    canSuggestQueue = false
    automaticStart = automatic
    if !automatic { failures = 0 }
    if !resuming {
      stopAfterTrack = false
      countedPlay = false
    }
    reset()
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
        let urls: [URL]
        let offline = library.downloads.file(song)
        if !song.local, let offline {
          route = "已下载"
          urls = [offline]
        } else if song.needsSource {
          let media =
            library.useLXCache
            ? await Task.detached(priority: .userInitiated) { LXMedia.lookup(song) }.value
            : LXMedia()
          try Task.checkCancellation()
          lyrics = Line.parse(media.lyrics ?? "")
          let resolver = library.active.map {
            Resolution(
              source: $0, song: song, quality: library.quality, matchCatalogs: library.matchCatalogs
            )
          }
          if let file = media.file {
            localPlayback = file
            route = "LX 本机缓存"
            fallback = resolver
            urls = [file.url]
          } else if let resolver {
            if let address = media.address, await Self.available(address) {
              try Task.checkCancellation()
              route = "LX 在线地址"
              fallback = resolver
              urls = [address]
            } else {
              try Task.checkCancellation()
              route = resolver.source.name
              urls = [try await resolve(resolver)]
            }
          } else {
            reset()
            if automaticStart && skipErrors {
              fail("缺少可用音源。")
              return
            }
            library.showSources = true
            syncSystem()
            return
          }
        } else {
          urls = try await Catalog.streams(song)
        }
        try Task.checkCancellation()
        alternatives = urls
        loadNext()
        if let file = offline?.deletingPathExtension().appendingPathExtension("lrc") {
          let text = await Task.detached { try? String(contentsOf: file, encoding: .utf8) }.value
          if !Task.isCancelled { lyrics = Line.parse(text ?? "") }
        } else if lyrics.isEmpty, song.source == "wy",
          let text = try? await Catalog.lyric(song, session: AppNetwork.shared.session),
          !Task.isCancelled
        {
          lyrics = Line.parse(text)
        }
      } catch {
        if !Task.isCancelled { fail(error.localizedDescription) }
      }
    }
  }
  private static func available(_ address: URL) async -> Bool {
    var request = URLRequest(url: address, timeoutInterval: 3)
    request.httpMethod = "HEAD"
    guard let (_, response) = try? await AppNetwork.shared.session.data(for: request),
      let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
      http.mimeType?.hasPrefix("audio/") == true
    else { return false }
    return true
  }

  private func loadNext(mismatch: Unverified? = nil) {
    guard checkOutput() else { return }
    if alternatives.isEmpty, let resolver = fallback {
      reset()
      waiting = true
      playing = true
      route = resolver.source.name
      work = Task {
        do {
          let url = try await resolve(resolver)
          try Task.checkCancellation()
          alternatives = [url]
          loadNext()
        } catch {
          if !Task.isCancelled {
            if let mismatch { offer(mismatch) } else { fail(error.localizedDescription) }
          }
        }
      }
      return
    }
    guard !alternatives.isEmpty else {
      if let mismatch {
        offer(mismatch)
        return
      }
      if let message = loader?.failure {
        fail("音频加载失败。" + message)
        return
      }
      fail(current?.local == true ? "无法播放文件，请确认文件仍在原位置且格式受支持。" : "这条音频暂时无法播放，请重试或切换音源。")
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
    pulse = PlaybackPulse(enabled: showPulse)
    if url.isFileURL, let song = current, !song.live, let file = LocalAudio.read(url),
      !song.needsSource
        || Self.matchesDuration(
          Double(file.length) / file.processingFormat.sampleRate, expected: song.duration),
      let audio = try? LocalAudio(
        file, sound: sound, volume: Float(volume), device: outputs.selected?.number,
        speed: speed, pulse: pulse, muted: !system)
    {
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
        self.progress.elapsed = seconds
        if !self.recorded, seconds > 0, let current = self.current { self.record(current) }
        if audio.duration - seconds < 2 { self.prepareNext(audio) }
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
    attempted = false
    upcoming = nil
    if let local, local.hasNext { local.start(at: progress.elapsed, playing: playing) }
  }
  private func prepareNext(_ audio: LocalAudio) {
    guard !attempted, !stopAfterTrack, sound.transition == .continuous else { return }
    attempted = true
    var plan = order
    let target =
      loop == .one && priority.isEmpty
      ? index : plan.next(from: index, count: queue.count, shuffle: shuffle, wrap: loop != .off)
    guard let i = target, queue.indices.contains(i), !blocks.blocks(queue[i]),
      let url = library.downloads.file(queue[i]),
      let file = LocalAudio.read(url), audio.append(file)
    else { return }
    upcoming = (i, plan)
  }
  private func didJoin(_ position: Int, order next: PlaybackOrder, audio: LocalAudio) {
    pulse.reset(enabled: showPulse)
    work?.cancel()
    coverTask?.cancel()
    artwork = nil
    localPlayback = nil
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
    av.replaceCurrentItem(with: item)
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
    if !song.live && item.duration.seconds.isFinite { progress.duration = item.duration.seconds }
    waiting = av.timeControlStatus == .waitingToPlayAtSpecifiedRate
    if !recorded && av.timeControlStatus == .playing && seconds > 0 {
      record(song)
    }
  }
  private func record(_ song: Song) {
    recorded = true
    failures = 0
    fallback = nil
    if !accepted {
      library.record(song, newPlay: !countedPlay)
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
    reset()
    if automaticStart && skipErrors && !stopAfterTrack {
      failures += 1
      if failures < 3, let nextIndex = advance(automatic: true), nextIndex != index {
        start(nextIndex, automatic: true)
        return
      }
    }
    failure = text
    library.notice = failures >= 3 ? "连续三首无法播放，已暂停。" + text : text
    syncSystem()
  }
  var playAction: String {
    if !playing { return "播放" }
    if waiting { return "取消加载" }
    return current?.live == true ? "停止直播" : "暂停"
  }
  var shuffleAction: String { shuffle ? "关闭随机播放" : "开启随机播放" }
  var sleepActive: Bool { sleepEnd != nil || stopAfterTrack }
  var sleepHint: String {
    if stopAfterTrack { return "定时停止 · 播完这首停止" }
    guard let sleepEnd else { return "定时停止播放" }
    return "定时停止 · " + sleepEnd.formatted(date: .omitted, time: .shortened)
  }
  func toggle() {
    if let local {
      if playing {
        local.pause()
        playing = false
      } else {
        playing = true
        local.resume()
      }
    } else if playing {
      if waiting || current?.live == true {
        reset()
      } else {
        av.pause()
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
  func advance(automatic: Bool) -> Int? {
    var cursor = index
    for _ in 0..<queue.count {
      guard
        let target = order.next(
          from: cursor, count: queue.count, shuffle: shuffle, wrap: !automatic || loop != .off)
      else { return nil }
      if !blocks.blocks(queue[target]) { return target }
      cursor = target
    }
    return nil
  }
  func next(automatic: Bool = false) {
    guard !queue.isEmpty else { return }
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
    guard !queue.isEmpty else { return }
    let target = order.previous(from: index, count: queue.count, shuffle: shuffle)
    start(target)
  }
  func seek(_ value: Double) {
    guard current?.live == false, progress.duration > 0, value.isFinite else { return }
    pulse.reset(enabled: showPulse)
    canSuggestQueue = false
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
