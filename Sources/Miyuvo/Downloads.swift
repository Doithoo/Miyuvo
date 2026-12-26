import AVFoundation
import MiyuvoNetwork
import SwiftUI

struct DownloadOptions: Codable {
  var folder = URL.musicDirectory.appending(path: "Miyuvo", directoryHint: .isDirectory)
  var grouped = false
  var naming = 0
  var quality = ""
  var limit = 2
  var lyrics = true
  var artwork = true
  static func safe(_ s: String) -> String {
    let clean = s.components(
      separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)
    )
    .joined(separator: " ").trimmingCharacters(
      in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
    var result = ""
    for char in clean {
      if result.utf8.count + char.utf8.count > 195 { break }
      result.append(char)
    }
    return result.isEmpty ? "未命名" : result
  }
  func base(_ song: Song, group: String?) -> URL {
    let parts =
      naming == 2
      ? [song.name] : naming == 1 ? [song.artist, song.name] : [song.name, song.artist]
    let dir =
      grouped
      ? group.map { folder.appending(component: Self.safe($0), directoryHint: .isDirectory) }
        ?? folder : folder
    return dir.appending(
      component: Self.safe(parts.filter { !$0.isEmpty }.joined(separator: " - ")))
  }
}

struct OfflineTrack: Codable, Identifiable {
  var song: Song
  let file: URL
  var extra: [URL] = []
  var batch: UUID?
  var group: String?
  var bytes: Int64
  var id: String { song.id }
  var actualBytes: Int64 {
    guard file.isFileURL, FileManager.default.isReadableFile(atPath: file.path),
      let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
      values.isRegularFile == true
    else { return 0 }
    return Int64(values.fileSize ?? 0)
  }
  var available: Bool { actualBytes > 0 }
}

enum DownloadFile {
  static func audius(_ row: Fields) -> Bool {
    row["is_downloadable"] as? Bool == true && row["is_download_gated"] as? Bool == false
      && (row["access"] as? Fields)?["download"] as? Bool != false
  }
  static func audiusAddress(_ song: Song, session: URLSession) async throws -> URL {
    let key = String(song.id.dropFirst(3))
    guard song.id.hasPrefix("au:"), !key.isEmpty, key.allSatisfy({ $0.isLetter || $0.isNumber })
    else {
      throw Problem("曲目标识无效。")
    }
    let base = "https://api.audius.co/v1/tracks/" + key
    let data = try await Catalog.request(base, ["app_name": "Miyuvo"], session: session)
    guard let row = (try JSONSerialization.jsonObject(with: data) as? Fields)?["data"] as? Fields,
      row.str("id") == key, audius(row), let url = URL(string: base + "/download?app_name=Miyuvo")
    else { throw Problem("创作者未开放免费下载。") }
    return url
  }

  static func canRetry(_ error: Error) -> Bool {
    if let failure = error as? URLError {
      switch failure.code {
      case .cancelled, .notConnectedToInternet, .userAuthenticationRequired,
        .userCancelledAuthentication, .cannotCreateFile, .cannotOpenFile, .cannotCloseFile,
        .cannotWriteToFile, .cannotRemoveFile, .cannotMoveFile, .noPermissionsToReadFile:
        return false
      default: return true
      }
    }
    return error is Problem || error is DecodingError
  }

  static func validate(_ temp: URL, response: URLResponse, song: Song) throws -> (String, Int64) {
    if (response as? HTTPURLResponse)?.statusCode == 407 { throw ProxyAuthenticationRequired() }
    guard let http = response as? HTTPURLResponse, [200, 206].contains(http.statusCode) else {
      throw Problem("下载失败（HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)）。")
    }
    let size = Int64(try temp.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
    let rangeTotal = http.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last
      .flatMap { Int64($0) }
    guard size > 0, size <= ResumeTransfer.byteLimit,
      http.statusCode == 206
        ? rangeTotal == size
        : (response.expectedContentLength < 0 || response.expectedContentLength == size),
      let audio = try? AVAudioFile(forReading: temp), audio.length > 0
    else { throw Problem("文件不完整或无法解码。") }
    let seconds = Double(audio.length) / audio.processingFormat.sampleRate
    guard seconds.isFinite, seconds > 0, Player.matchesDuration(seconds, expected: song.duration)
    else { throw Problem("音频长度与歌曲不符，可能是试听片段。") }
    let formats: [AudioFormatID: String] = [
      kAudioFormatMPEGLayer3: "mp3", kAudioFormatFLAC: "flac", kAudioFormatAppleLossless: "m4a",
      kAudioFormatMPEG4AAC: "m4a", kAudioFormatLinearPCM: "wav",
    ]
    let ext = ((response.suggestedFilename ?? "") as NSString).pathExtension.lowercased()
    guard var type = formats[audio.fileFormat.streamDescription.pointee.mFormatID] else {
      throw Problem("暂不支持这种音频格式。")
    }
    if ["aac", "aiff", "aif", "caf"].contains(ext) { type = ext }
    return (type, size)
  }

  static func receive(
    _ song: Song, url: URL, sourceID: String?, quality: String, session: URLSession,
    resume: ResumeTransfer, progress: @escaping @Sendable (Double) -> Void
  ) async throws -> (URL, String, Int64) {
    try Task.checkCancellation()
    for attempt in 0...1 {
      do {
        let (temp, response) = try await resume.fetch(
          session: session, url: url, quality: quality, allowResume: attempt == 0,
          sourceID: sourceID, progress: progress)
        do {
          try Task.checkCancellation()
          let (ext, size) = try validate(temp, response: response, song: song)
          return (temp, ext, size)
        } catch {
          try? FileManager.default.removeItem(at: temp)
          throw error
        }
      } catch {
        try Task.checkCancellation()
        if !resume.usedResume || attempt > 0 || !canRetry(error) { throw error }
      }
    }
    throw URLError(.cannotDecodeContentData)
  }

  static func save(_ temp: URL, base: URL, ext: String) throws -> URL {
    let fm = FileManager.default
    try fm.createDirectory(at: base.deletingLastPathComponent(), withIntermediateDirectories: true)
    for i in 1...999 {
      let name = base.lastPathComponent + (i == 1 ? "" : " (\(i))")
      let destination = base.deletingLastPathComponent().appending(component: name + "." + ext)
      if fm.fileExists(atPath: destination.path) { continue }
      try fm.moveItem(at: temp, to: destination)
      return destination
    }
    throw Problem("同名文件过多，请更换保存目录。")
  }
}

@MainActor @Observable final class Downloads {
  struct Job: Identifiable, Codable {
    var paused = false
    let song: Song
    let group: String?
    var id: String { song.id }
    var batch: UUID?
    var progress: Double?
    var error: String?
  }
  @ObservationIgnored var resolveStream: (Resolution) async throws -> Resolution.Stream = {
    try await $0.stream()
  }
  private(set) var backupLabels = [String: String]()
  @ObservationIgnored private var transfers = [String: ResumeTransfer]()
  let resumeFolder: URL
  private let tasksFile: URL
  private func saveJobs() {
    do { try JSONEncoder().encode(jobs).write(to: tasksFile, options: .atomic) } catch {
      library?.notice = "无法保存下载队列，请检查磁盘空间。"
    }
  }
  func pause(_ id: String) {
    guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
    transfers[id]?.stop(discard: false)
    running.removeValue(forKey: id)?.cancel()
    backupLabels[id] = nil
    jobs[i].paused = true
    jobs[i].progress = nil
    jobs[i].error = nil
    saveJobs()
    pump()
  }
  func pauseAll() {
    for (id, task) in running {
      transfers[id]?.stop(discard: false)
      task.cancel()
    }
    running.removeAll()
    backupLabels.removeAll()
    for i in jobs.indices where jobs[i].error == nil {
      jobs[i].paused = true
      jobs[i].progress = nil
    }
    saveJobs()
  }
  func resumeAll() {
    guard !AppNetwork.shared.offline else { return }
    for i in jobs.indices where jobs[i].paused || jobs[i].error != nil {
      jobs[i].paused = false
      jobs[i].error = nil
    }
    saveJobs()
    pump()
  }
  func locate(_ item: OfflineTrack) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.audio]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    guard let audio = LocalAudio.read(url), audio.length > 0,
      Player.matchesDuration(
        Double(audio.length) / audio.processingFormat.sampleRate, expected: item.song.duration),
      !records.contains(where: { $0.file == url && $0.id != item.id })
    else {
      library?.notice = "音频无法读取、已被使用或时长不符。"
      return
    }
    do {
      let bytes = Int64(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
      var moved = OfflineTrack(song: item.song, file: url, bytes: bytes)
      let jpg = url.deletingPathExtension().appendingPathExtension("jpg")
      if FileManager.default.fileExists(atPath: jpg.path) { moved.song.art = jpg.path }
      try persist(records.map { $0.id == item.id ? moved : $0 })
    } catch { library?.notice = error.localizedDescription }
  }
  struct Batch: Identifiable {
    let id: UUID
    let label: String
  }
  var batches: [Batch] {
    var ids = Set<UUID>()
    let grouped = Dictionary(grouping: jobs, by: \.batch)
    let done = Dictionary(grouping: records, by: \.batch)
    let quality = options.quality.isEmpty ? library?.quality : options.quality
    return jobs.compactMap { job in
      guard let id = job.batch, let title = job.group, ids.insert(id).inserted,
        let items = grouped[id]
      else { return nil }
      let count = done[id]?.count ?? 0
      let rate = quality == "320k" ? 40000.0 : 16000.0
      var text = "\(title)  ·  \(count) / \(items.count+count) 首"
      if ["128k", "320k"].contains(quality),
        items.allSatisfy({ $0.song.needsSource && (0.01...100000).contains($0.song.duration) })
      {
        let bytes = items.reduce(0.0) { $0 + rate * $1.song.duration * (1 - ($1.progress ?? 0)) }
        text +=
          "  ·  还需约 " + ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
      } else {
        text += "  ·  剩余大小未知"
      }
      return Batch(id: id, label: text)
    }
  }
  var availableSpace: String {
    let target =
      FileManager.default.fileExists(atPath: options.folder.path)
      ? options.folder : options.folder.deletingLastPathComponent()
    guard
      let count = try? target.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        .volumeAvailableCapacity
    else { return "未知" }
    return ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
  }
  var estimate: String {
    let quality = options.quality.isEmpty ? library?.quality ?? "" : options.quality
    guard quality == "128k" || quality == "320k",
      pending.allSatisfy({ $0.duration > 0 && $0.duration < 100000 && $0.needsSource })
    else { return "" }
    let bytes = pending.reduce(0.0) { $0 + $1.duration } * (quality == "128k" ? 16000 : 40000)
    return "预计约 " + ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) + "。"
  }
  private let index: URL
  private let settings: URL
  private(set) var records = [OfflineTrack]()
  private(set) var jobs = [Job]()
  @ObservationIgnored private var running = [String: Task<Void, Never>]()
  @ObservationIgnored weak var library: Library?
  var options = DownloadOptions() {
    didSet {
      try? JSONEncoder().encode(options).write(to: settings, options: .atomic)
      pump()
    }
  }
  var issue: String?
  var removing: OfflineTrack?
  var duplicates = [Song]()
  var pending = [Song]()
  var skipped = 0
  var group: String?
  var saved: [Song] { records.map(\.song) }
  func inventory(_ songs: [Song]) -> (songs: [Song], bytes: Int64) {
    let ids = Set(songs.map(\.id))
    var usable = Set<String>()
    var seen = Set<URL>()
    var bytes: Int64 = 0
    for record in records where ids.contains(record.id) {
      let size = record.actualBytes
      guard size > 0 else { continue }
      usable.insert(record.id)
      if seen.insert(record.file).inserted { bytes += size }
    }
    return (songs.filter { usable.contains($0.id) }, bytes)
  }
  func playable(_ songs: [Song]) -> [Song] { inventory(songs).songs }

  var diskUsage: (audio: Int64, extras: Int64) {
    var seen = Set<URL>()
    func size(_ file: URL) -> Int64 {
      guard seen.insert(file).inserted else { return 0 }
      return Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
    return (
      inventory(saved).bytes,
      records.flatMap(\.extra).reduce(0) { $0 + size($1) }
    )
  }
  var size: String {
    if records.isEmpty { return "0 KB" }
    return ByteCountFormatter.string(
      fromByteCount: diskUsage.audio, countStyle: .file)
  }
  init(root: URL) {
    resumeFolder =
      root == LocalFiles.root
      ? URL.cachesDirectory.appending(path: "Miyuvo/Resume") : root.appending(path: "Resume")
    tasksFile = root.appending(path: "PendingDownloads.json")
    index = root.appending(path: "Downloads.json")
    settings = root.appending(path: "DownloadOptions.json")
    if let data = try? Data(contentsOf: settings),
      let saved = try? JSONDecoder().decode(DownloadOptions.self, from: data)
    {
      options = saved
    }
    if root != LocalFiles.root { options.folder = root.appending(path: "Music") }
    if let data = try? Data(contentsOf: index) {
      do { records = try JSONDecoder().decode([OfflineTrack].self, from: data) } catch {
        issue = "下载索引无法读取。请备份 Downloads.json 后检查文件。"
      }
    }
    if let data = try? Data(contentsOf: tasksFile) {
      do {
        var seen = Set(records.filter(\.available).map(\.id))
        jobs = try JSONDecoder().decode([Job].self, from: data).filter {
          $0.song.supportsDownload && seen.insert($0.id).inserted
        }.map { job in
          var saved = job
          saved.paused = saved.error == nil
          saved.progress = nil
          return saved
        }
      } catch { issue = "下载队列无法读取，请检查 PendingDownloads.json。" }
    }
  }
  func record(_ id: String) -> OfflineTrack? { records.first { $0.id == id } }
  func file(_ song: Song) -> URL? {
    if song.local {
      guard let url = song.url, url.isFileURL, FileManager.default.isReadableFile(atPath: url.path),
        (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
      else { return nil }
      return url
    }
    guard let item = record(song.id), item.available else { return nil }
    return item.file
  }
  func ask(_ songs: [Song], group: String? = nil) {
    guard !AppNetwork.shared.offline else {
      library?.notice = "请先退出离线播放。"
      return
    }
    let plan = candidates(songs)
    self.group = group
    duplicates = plan.duplicates
    pending = plan.fresh
    skipped = songs.count - pending.count - duplicates.count
    if pending.isEmpty && duplicates.isEmpty { library?.notice = "所选歌曲已在本机或下载列表中，或不支持下载。" }
  }
  func candidates(_ songs: [Song]) -> (fresh: [Song], duplicates: [Song]) {
    guard !AppNetwork.shared.offline, songs.contains(where: \.supportsDownload) else {
      return ([], [])
    }
    var duplicates = [Song]()
    let local = library?.data.local ?? []
    let imported = Dictionary(grouping: local, by: Recording.init)
    let existing = records.filter(\.available).map(\.song) + jobs.map(\.song)
    var known = Dictionary(grouping: existing, by: Recording.init)
    var seen = Set(existing.map(\.id))
    let fresh = songs.filter {
      guard $0.supportsDownload, seen.insert($0.id).inserted else { return false }
      let song = $0
      if let key = Recording(song) {
        if known[key]?.contains(where: { Recording.same(song, $0) }) == true { return false }
        known[key, default: []].append(song)
        if imported[key]?.contains(where: { Recording.same(song, $0) && file($0) != nil }) == true {
          duplicates.append(song)
          return false
        }
      }
      return true
    }
    return (fresh, duplicates)
  }
  func enqueue(_ requested: [Song]? = nil) {
    let songs = requested ?? pending
    pending = []
    duplicates = []
    let batch = UUID()
    for song in songs where !jobs.contains(where: { $0.id == song.id }) {
      jobs.append(Job(song: song, group: group, batch: batch))
    }
    pump()
  }
  func cancel(_ id: String) {
    backupLabels[id] = nil
    (transfers.removeValue(forKey: id) ?? ResumeTransfer(folder: resumeFolder, id: id)).stop(
      discard: true)
    running.removeValue(forKey: id)?.cancel()
    jobs.removeAll { $0.id == id }
    pump()
  }
  func retry(_ id: String) {
    if let i = jobs.firstIndex(where: { $0.id == id }) {
      jobs[i].paused = false
      jobs[i].error = nil
      jobs[i].progress = nil
    }
    pump()
  }
  func persist(_ new: [OfflineTrack]) throws {
    guard issue == nil else { throw Problem("下载索引不可用。") }
    try JSONEncoder().encode(new).write(to: index, options: .atomic)
    library?.invalidateMembership()
    records = new
  }
  func remove(_ item: OfflineTrack, trash: Bool) throws {
    if trash {
      for url in [item.file] + item.extra where FileManager.default.fileExists(atPath: url.path) {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
      }
    }
    try persist(records.filter { $0.id != item.id })
  }
  private func trackProgress(_ id: String, transfer: ResumeTransfer) -> @Sendable (Double) -> Void {
    { [weak self, weak transfer] value in
      Task { @MainActor in
        guard let self, let transfer, self.transfers[id] === transfer,
          let i = self.jobs.firstIndex(where: { $0.id == id }),
          !self.jobs[i].paused, self.jobs[i].error == nil
        else { return }
        if value - (self.jobs[i].progress ?? -1) >= 0.01 { self.jobs[i].progress = value }
      }
    }
  }

  // Each candidate owns resolution, transfer and validation. Saving the file and
  // committing the index happen once, outside the source retry loop.
  private func receive(
    _ job: Job, library: Library, quality: String, route: NetworkRoute, session: URLSession
  ) async throws -> (URL, String, Int64, Resolution?) {
    let song = job.song
    let id = job.id
    let primary = song.source == "audius" ? nil : library.active
    guard song.supportsDownload, song.source == "audius" || primary != nil else {
      throw Problem("请先选择有权下载的自定义音源。")
    }
    let backups = primary.map { library.fallbackSources(after: $0) } ?? []
    let candidates: [Script?] = [primary] + backups
    var attempted = 0
    var last = "请检查网络或更换音源。"
    func checkSettings() throws {
      try Task.checkCancellation()
      guard !AppNetwork.shared.offline, AppNetwork.shared.session === session else {
        throw Problem("网络设置已更改，请重试。")
      }
      if let primary, !library.allows(primary, primary: primary) {
        throw Problem("主音源已更改，请重试。")
      }
    }

    for source in candidates {
      try checkSettings()
      if let source, let primary, !library.allows(source, primary: primary) { continue }
      let transfer = ResumeTransfer(folder: resumeFolder, id: id)
      transfers[id]?.retire()
      transfers[id] = transfer
      if let index = jobs.firstIndex(where: { $0.id == id }) { jobs[index].progress = nil }
      if let source, attempted > 0 { backupLabels[id] = library.sourceLabel(source) }
      attempted += 1
      do {
        let url: URL
        let provider: Resolution?
        if let source, let primary {
          let stream = try await resolveStream(
            Resolution(
              source: source, song: song, quality: quality, network: route, matchCatalogs: false))
          try checkSettings()
          guard library.allows(source, primary: primary) else { continue }
          url = stream.url
          provider = stream.lyricProvider
        } else {
          url = try await DownloadFile.audiusAddress(song, session: session)
          try checkSettings()
          provider = nil
        }
        let (temp, ext, bytes) = try await DownloadFile.receive(
          song, url: url, sourceID: source?.id, quality: quality, session: session,
          resume: transfer,
          progress: trackProgress(id, transfer: transfer))
        do { try checkSettings() } catch {
          try? FileManager.default.removeItem(at: temp)
          throw error
        }
        if let source, let primary, !library.allows(source, primary: primary) {
          try? FileManager.default.removeItem(at: temp)
          continue
        }
        return (temp, ext, bytes, provider)
      } catch {
        try checkSettings()
        guard source != nil, DownloadFile.canRetry(error) else { throw error }
        last = (error as? Problem)?.localizedDescription ?? PlaybackAttempt.reason(error)
      }
    }
    if attempted > 1 { throw Problem("已尝试 \(attempted) 个音源，仍未能下载。\(last)") }
    throw Problem(last)
  }

  private func pump() {
    guard let library else { return }
    saveJobs()
    guard !AppNetwork.shared.offline else { return }
    while running.count < min(4, max(1, options.limit)),
      let job = jobs.first(where: { !$0.paused && $0.error == nil && running[$0.id] == nil })
    {
      let quality = options.quality.isEmpty ? library.quality : options.quality
      let options = self.options
      let route = AppNetwork.shared.route
      let session = AppNetwork.shared.session
      let id = job.id
      running[id] = Task { [weak self] in
        guard let self else { return }
        do {
          guard issue == nil else { throw Problem("下载索引不可用。") }
          let (temp, ext, bytes, provider) = try await receive(
            job, library: library, quality: quality, route: route, session: session)
          defer { try? FileManager.default.removeItem(at: temp) }
          try Task.checkCancellation()
          let base = options.base(job.song, group: job.group)
          let url = try DownloadFile.save(temp, base: base, ext: ext)
          var item = OfflineTrack(
            song: job.song, file: url, batch: job.batch, group: job.group, bytes: bytes)
          do { try persist([item] + records.filter { $0.id != id }) } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
          }
          library.guide.offer(.download)
          jobs.removeAll { $0.id == id }
          transfers[id]?.stop(discard: true)
          backupLabels[id] = nil
          transfers[id] = nil
          running[id] = nil
          pump()
          let extra = await Self.sidecars(
            job.song, options: options, session: session, provider: provider)
          guard record(id)?.file == url, item.available else { return }
          for (suffix, data) in extra {
            let file = url.deletingPathExtension().appendingPathExtension(suffix)
            if (try? data.write(to: file, options: .withoutOverwriting)) != nil {
              item.extra.append(file)
              item.bytes += Int64(data.count)
              if suffix == "jpg" { item.song.art = file.path }
            }
          }
          try? persist(records.map { $0.id == id ? item : $0 })
        } catch {
          guard !Task.isCancelled else { return }
          if let i = jobs.firstIndex(where: { $0.id == id }) {
            jobs[i].progress = nil
            if error is ProxyAuthenticationRequired || error is Problem {
              jobs[i].error = error.localizedDescription
            } else if (error as? URLError)?.code == .notConnectedToInternet {
              jobs[i].error = "网络已断开，请在恢复连接后重试。"
            } else {
              jobs[i].error = "无法完成下载，请检查网络、保存目录和可用空间。"
            }
          }
          backupLabels[id] = nil
          transfers[id] = nil
          running[id] = nil
          pump()
        }
      }
    }
  }
  nonisolated static func sidecars(
    _ song: Song, options: DownloadOptions, session: URLSession, provider: Resolution?
  ) async -> [(String, Data)] {
    var files = [(String, Data)]()
    if options.lyrics {
      let text = await Catalog.onlineLyrics(song, provider: provider, session: session)
      if let text, !Line.parse(text).isEmpty { files.append(("lrc", Data(text.utf8))) }
    }
    if options.artwork, song.art.hasPrefix("https://"), let url = URL(string: song.art),
      let (tmp, response) = try? await session.download(from: url)
    {
      defer { try? FileManager.default.removeItem(at: tmp) }
      if (response as? HTTPURLResponse)?.statusCode == 200,
        let size = try? tmp.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 10_000_000,
        let source = CGImageSourceCreateWithURL(tmp as CFURL, nil),
        let image = Cover.thumbnail(source),
        let data = NSBitmapImageRep(cgImage: image).representation(
          using: .jpeg, properties: [.compressionFactor: 0.88])
      {
        files.append(("jpg", data))
      }
    }
    return files
  }
}

extension Catalog {
  static func onlineLyrics(_ song: Song, provider: Resolution?, session: URLSession) async
    -> String?
  {
    if song.source == "wy", let text = try? await lyric(song, session: session),
      !Line.parse(text).isEmpty
    {
      return text
    }
    guard !Task.isCancelled, let provider else { return nil }
    return try? await provider.lyrics()
  }

  static func lyric(_ song: Song, session: URLSession) async throws -> String? {
    let data = try await request(
      "https://music.163.com/api/song/lyric",
      ["id": String(song.id.dropFirst(3)), "lv": "-1", "tv": "-1"], session: session)
    guard let obj = try JSONSerialization.jsonObject(with: data) as? Fields,
      let main = (obj["lrc"] as? Fields)?.str("lyric"), !main.isEmpty
    else { return nil }
    return main + "\n" + ((obj["tlyric"] as? Fields)?.str("lyric") ?? "")
  }
}
