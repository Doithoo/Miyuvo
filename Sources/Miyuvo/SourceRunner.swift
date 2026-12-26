import Foundation
import MiyuvoNetwork

struct ProxyAuthenticationRequired: LocalizedError {
  var errorDescription: String? { "代理要求身份验证（HTTP 407），请检查网络设置。" }
}

/// One short-lived JavaScriptCore process per resolution. No filesystem or shell API is exposed.
struct Resolution {
  let source: Script
  let song: Song
  let quality: String
  let network: NetworkRoute?

  let matchCatalogs: Bool

  struct Stream {
    var url: URL
    var route: String
    var retry: Resolution?
    var lyricProvider: Resolution?
    var platforms: [String] = []
  }

  struct Reply: Decodable {
    var url: String?
    var platforms: [String]
    var quality: String
    var standard: Bool
    var statuses: [Int]
    var networkFailed: Bool
    var supportsLyrics: Bool?
    var lyrics: String?
  }

  private enum Step {
    case request(Song, String)
    case search(Provider)
  }
  private var steps: [Step] = []
  private var used = Set<URL>()
  private var deadline: Date?

  init(
    source: Script, song: Song, quality: String, network: NetworkRoute? = nil,
    matchCatalogs: Bool = true
  ) {
    self.source = source
    self.song = song
    self.quality = quality
    self.network = network
    self.matchCatalogs = matchCatalogs
    steps = [.request(song, quality)]
  }

  func resolve() async throws -> URL { try await stream().url }

  func stream() async throws -> Stream {
    let route = await AppNetwork.shared.route
    let session = URLSession(configuration: (network ?? route).configuration())
    defer { session.finishTasksAndInvalidate() }
    return try await stream { track, quality in
      try await run(track, quality: quality, route: network ?? route)
    } search: { query, provider in
      try await Catalog.search(query, in: provider, session: session)
    }
  }

  // A continuation is returned with each URL so AVPlayer can resume the same
  // finite plan on early media failure without starting the first request again.
  func stream(
    request: (Song, String) async throws -> Reply,
    search: (String, Provider) async throws -> [Song]
  ) async throws -> Stream {
    var plan = self
    let end = plan.deadline ?? Date().addingTimeInterval(30)
    plan.deadline = end
    var codes = Set<Int>()
    var unsupported = false
    var catalogFailed = false
    var networkFailed = false
    while !plan.steps.isEmpty && end > Date() {
      try Task.checkCancellation()
      let track: Song
      let preferred: String
      switch plan.steps.removeFirst() {
      case .request(let candidate, let type):
        track = candidate
        preferred = type
      case .search(let provider):
        do {
          let candidates = try await search(song.name + " " + song.artist, provider)
          guard let other = Self.equivalent(song, in: candidates) else { continue }
          track = other
          preferred = "128k"
        } catch {
          try Task.checkCancellation()
          catalogFailed = true
          continue
        }
      }
      try Task.checkCancellation()
      let reply = try await request(track, preferred)
      try Task.checkCancellation()
      let address = reply.url.flatMap(Self.webURL)
      let errors = reply.statuses.filter { (400...599).contains($0) }
      if address == nil {
        codes.formUnion(errors)
        if errors.contains(407) { throw ProxyAuthenticationRequired() }
        if reply.networkFailed && reply.statuses.isEmpty {
          // A failed endpoint should not discard other catalogs already
          // advertised by the same script. Never switch scripts or proxies.
          networkFailed = true
        }
        if !reply.statuses.isEmpty && reply.statuses.allSatisfy({ [401, 403, 429].contains($0) }) {
          break
        }
      }
      if track.id == song.id && preferred == quality {
        unsupported = reply.quality.isEmpty
        if reply.standard && !reply.networkFailed && !errors.contains(429) && !errors.contains(403)
          && preferred != "128k"
        {
          plan.steps.append(.request(song, "128k"))
        }
        if matchCatalogs && song.duration > 0 && !song.artist.isEmpty && !song.name.isEmpty {
          for (id, provider) in [("kw", Provider.kw), ("wy", Provider.wy)]
          where id != song.source && reply.platforms.contains(id) {
            plan.steps.append(.search(provider))
          }
        }
      }
      if let address, plan.used.insert(address).inserted {
        let label =
          ["kw": "酷我", "wy": "网易云", "mg": "咪咕", "kg": "酷狗", "tx": "QQ音乐"][track.source]
          ?? track.source
        let route = [source.name, label, QualityLabel.display(reply.quality)].joined(
          separator: " · ")
        let lyricProvider =
          reply.supportsLyrics == true
          ? Resolution(
            source: source, song: track, quality: reply.quality, network: network,
            matchCatalogs: false)
          : nil
        return Stream(
          url: address, route: route, retry: plan.steps.isEmpty ? nil : plan,
          lyricProvider: lyricProvider, platforms: reply.platforms)
      }
    }
    try Task.checkCancellation()
    if end <= Date() { throw Problem("获取播放地址超时，请稍后重试。") }
    if networkFailed && codes.isEmpty && used.isEmpty {
      throw Problem("音源请求失败，请检查网络、代理或音源服务。")
    }
    if !used.isEmpty { throw Problem("音源返回的音频无法播放，请切换音源或选择其他版本。") }
    var message = unsupported ? "\(source.name) 不支持原曲平台。" : "\(source.name) 未取得《\(song.name)》的播放地址。"
    if catalogFailed { message += "备用曲库连接失败。" }
    if !codes.isEmpty {
      message +=
        "请求返回 HTTP " + codes.sorted().prefix(5).map { String($0) }.joined(separator: "、") + "。"
    }
    if codes.contains(429) {
      message += "部分请求受限，请稍后重试。"
    } else if codes.contains(403) {
      message += "服务拒绝了请求，请检查音源。"
    } else {
      message += "请切换音源或选择其他版本。"
    }
    throw Problem(message)
  }

  static func equivalent(_ song: Song, in candidates: [Song]) -> Song? {
    func key(_ value: String) -> String {
      value.lowercased().filter { $0.isLetter || $0.isNumber }
    }
    let title = key(song.name)
    let artist = key(song.artist)
    guard !title.isEmpty, !artist.isEmpty, song.duration > 0 else { return nil }
    let versions = candidates.filter {
      key($0.name) == title && $0.duration > 0 && abs($0.duration - song.duration) <= 3
    }
    func closest(_ matches: [Song]) -> Song? {
      matches.min { abs($0.duration - song.duration) < abs($1.duration - song.duration) }
    }
    if let exact = closest(versions.filter { key($0.artist) == artist }) { return exact }
    // Some catalogs credit a composer after the performer. Accept a missing
    // secondary credit only with the same album and a tighter duration check.
    let album = key(song.album)
    let credits = song.artist.split(separator: "、").map { key(String($0)) }
    guard !album.isEmpty, let lead = credits.first, !lead.isEmpty else { return nil }
    return closest(
      versions.filter { other in
        guard key(other.album) == album, abs(other.duration - song.duration) <= 1 else {
          return false
        }
        let names = other.artist.split(separator: "、").map { key(String($0)) }
        return names.first == lead
          && ((credits.count == 2 && names.count == 1)
            || (credits.count == 1 && names.count == 2))
      })
  }

  func lyrics() async throws -> String? {
    try Task.checkCancellation()
    let route = await AppNetwork.shared.route
    return try await run(song, quality: quality, route: network ?? route, lyricsOnly: true).lyrics
  }

  private func run(_ song: Song, quality: String, route: NetworkRoute, lyricsOnly: Bool = false)
    async throws -> Reply
  {
    guard let metadata = song.meta else { throw Problem("缺少曲目信息。") }
    return try await Self.execute(source: source, platform: song.source, metadata: metadata,
      quality: quality, route: route, lyricsOnly: lyricsOnly, initializeOnly: false)
  }

  // With an empty library there is no song to send. End after the script
  // registers its handler and advertises compatible platforms.
  static func initialize(_ source: Script, route: NetworkRoute) async throws -> [String] {
    let reply = try await execute(source: source, platform: "", metadata: "{}", quality: "",
      route: route, lyricsOnly: false, initializeOnly: true)
    guard !reply.platforms.isEmpty else { throw Problem("脚本没有声明兼容的播放平台，请检查音源版本。") }
    return reply.platforms
  }

  private static func execute(source: Script, platform: String, metadata: String, quality: String,
    route: NetworkRoute, lyricsOnly: Bool, initializeOnly: Bool) async throws -> Reply {
    try Task.checkCancellation()
    let settings = try JSONSerialization.jsonObject(with: JSONEncoder().encode(route))
    let payload = try JSONSerialization.data(
      withJSONObject: [
        "scriptInfo": source.scriptInfo(try source.decoded()),
        "structuredReply": true, "network": settings, "platform": platform, "metadata": metadata, "initializeOnly": initializeOnly,
        "quality": quality, "lyricsOnly": lyricsOnly,
      ] as Fields)
    let process = Process()
    if Bundle.main.bundleURL.pathExtension == "app" {
      process.executableURL = Bundle.main.bundleURL.appending(
        path: "Contents/Helpers/MiyuvoSource.app/Contents/MacOS/MiyuvoSource")
    } else if let tests = Bundle.allBundles.first(where: { $0.bundleURL.pathExtension == "xctest" })
    {
      process.executableURL = tests.bundleURL.deletingLastPathComponent().appending(
        path: "MiyuvoSource")
    } else {
      process.executableURL = Bundle.main.executableURL?.deletingLastPathComponent().appending(
        path: "MiyuvoSource")
    }
    let input = Pipe()
    let output = Pipe()
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
          do {
            try process.run()
            DispatchQueue.global().asyncAfter(deadline: .now() + 18) {
              if process.isRunning { process.terminate() }
            }
            try input.fileHandleForWriting.write(contentsOf: payload)
            try input.fileHandleForWriting.close()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            switch process.terminationStatus {
            case 0, 3, 5:
              let reply = try JSONDecoder().decode(Reply.self, from: data)
              continuation.resume(returning: reply)
            case 4: throw Problem("音源脚本运行出错，请更新脚本或切换音源。")
            case 15: throw Problem("音源响应超时，请检查网络或更换音源。")
            default: throw Problem("音源进程未能完成请求，请更新音源或重试。")
            }
          } catch {
            if process.isRunning { process.terminate() }
            continuation.resume(throwing: error)
          }
        }
      }
    } onCancel: {
      if process.isRunning { process.terminate() }
    }
  }

  static func webURL(_ text: String) -> URL? {
    guard text.utf8.count < 16384, let url = URL(string: text),
      ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
      url.host != nil, url.user == nil, url.password == nil
    else { return nil }
    return url
  }

}
