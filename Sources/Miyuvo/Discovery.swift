import Foundation
import Observation

enum ShelfSource: String, CaseIterable, Codable {
  case wy = "网易云"
  case kw = "酷我"
  case tx = "QQ音乐"
  case kg = "酷狗"
  case audius = "Audius"

  var key: String {
    switch self {
    case .wy: return "wy"
    case .kw: return "kw"
    case .tx: return "tx"
    case .kg: return "kg"
    case .audius: return "au"
    }
  }

  var categories: [(String, Int)] {
    switch self {
    case .wy:
      return [
        "全部", "华语", "欧美", "日语", "流行", "轻音乐", "古典", "摇滚", "民谣", "电子", "爵士", "治愈", "运动", "学习", "夜晚",
      ].map { ($0, 0) }
    case .kw:
      return [
        ("全部", 0), ("华语", 37), ("欧美", 35), ("粤语", 13), ("流行", 393), ("轻音乐", 173), ("古风", 127),
        ("民谣", 392), ("古典", 390), ("摇滚", 389), ("电子", 391), ("爵士", 397), ("运动", 366), ("学习", 1876),
        ("清晨", 353), ("睡眠", 354),
      ]
    case .tx:
      return [
        ("全部", 10_000_000), ("华语", 165), ("欧美", 167), ("粤语", 166), ("流行", 6), ("摇滚", 11),
        ("伤感", 52),
      ]
    case .kg:
      return [
        ("全部", 0), ("经典", 12), ("粤语", 19), ("英语", 20), ("日语", 21), ("轻音乐", 34), ("安静", 44),
        ("励志", 81), ("韩语", 23), ("舞曲", 10), ("90后", 76), ("80后", 14), ("70后", 13),
      ]
    case .audius: return [("本周", 0), ("本月", 1), ("年度", 2)]
    }
  }
  var topics: [String] { categories.map { $0.0 } }
  static let periods = ["week", "month", "year"]
}

struct Shelf: Hashable, Identifiable, Codable {
  let source: ShelfSource
  let key: String
  let title: String
  let subtitle: String
  let art: String
  let chart: Bool
  var count = 0
  var plays = 0
  var id: String {
    // Preserve saved IDs and keep independent chart and playlist ID spaces apart.
    let prefix = chart && source != .wy && source != .audius ? "chart:" : ""
    return "shelf:\(source.key):\(prefix)\(key)"
  }
  var audience: String {
    if plays >= 100_000_000 { return String(format: "%.1f亿", Double(plays) / 100_000_000) }
    if plays >= 10_000 { return String(format: "%.1f万", Double(plays) / 10_000) }
    return "\(plays)"
  }

  static func highlights(_ source: ShelfSource) -> [Shelf] {
    let choices: [(String, String)]
    switch source {
    case .wy: choices = [("3778678", "热歌榜"), ("19723756", "飙升榜"), ("3779629", "新歌榜")]
    case .kw: choices = [("16", "热歌榜"), ("93", "飙升榜"), ("17", "新歌榜")]
    case .tx: choices = [("26", "热歌榜"), ("62", "飙升榜"), ("27", "新歌榜")]
    case .kg: choices = [("8888", "TOP 500"), ("6666", "飙升榜"), ("74534", "新歌榜")]
    case .audius:
      choices = [("time:week", "本周热榜"), ("time:month", "本月热榜"), ("time:allTime", "历史热榜")]
    }
    return zip(choices, ["sunset", "mist", "moon"]).map { pair, art in
      Shelf(
        source: source, key: pair.0, title: pair.1, subtitle: source.rawValue, art: art, chart: true
      )
    }
  }
}

struct PlaylistPage {
  static let size = 24
  let items: [Shelf]
  let totalPages: Int?
  let hasMore: Bool

  init(items: [Shelf], rawCount: Int, page: Int, total: Int?, more: Bool?) {
    self.items = items
    // Measure pagination before deduplicating or filtering private playlists.
    if let total, total > 0 {
      totalPages = (total - 1) / Self.size + 1
    } else if rawCount > 0 && (more == false || (more == nil && rawCount <= Self.size)) {
      totalPages = page + 1
    } else {
      totalPages = nil
    }
    hasMore = totalPages.map { page + 1 < $0 } ?? more ?? (rawCount > Self.size)
  }
}

extension Catalog {
  static func coverURL(_ value: String, size: Int = 400) -> String {
    guard var components = URLComponents(string: value),
      let host = components.host, components.user == nil, components.password == nil,
      components.scheme == "https" || components.scheme == "http"
    else { return "mist" }
    components.scheme = "https"
    if host.hasSuffix(".music.126.net") && components.query == nil {
      components.query = "param=\(size)y\(size)"
    }
    return components.string ?? "mist"
  }

  static func shelves(_ data: Data, source: ShelfSource, chart: Bool = false) throws -> [Shelf] {
    try shelfPage(data, source: source, chart: chart, page: 0).items
  }

  static func shelfPage(_ data: Data, source: ShelfSource, chart: Bool = false, page: Int) throws
    -> PlaylistPage
  {
    if source != .wy && source != .audius {
      return try PlatformCatalog.shelves(data, source: source, chart: chart, page: page)
    }
    let key = source == .audius ? "data" : (chart ? "list" : "playlists")
    guard let obj = try JSONSerialization.jsonObject(with: data) as? Fields,
      let items = obj[key] as? [Fields]
    else { throw Problem("暂时无法读取歌单，请稍后重试。") }
    let rows = chart ? items[...] : items.prefix(PlaylistPage.size)
    var seen = Set<String>()
    let shelves = rows.compactMap { row -> Shelf? in
      let id = row.str("id")
      let title = row.str(source == .wy ? "name" : "playlist_name")
      guard !title.isEmpty, !id.isEmpty, id.utf8.count <= 40,
        id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
        row["is_stream_gated"] as? Bool != true, row["is_private"] as? Bool != true,
        seen.insert(id).inserted
      else { return nil }
      let creator =
        (row["creator"] as? Fields)?.str("nickname") ?? (row["user"] as? Fields)?.str("name") ?? ""
      let art =
        source == .wy ? row.str("coverImgUrl") : (row["artwork"] as? Fields)?.str("480x480") ?? ""
      let subtitle = chart ? row.str("updateFrequency") : creator
      return Shelf(
        source: source, key: id, title: title,
        subtitle: subtitle.isEmpty ? source.rawValue : subtitle,
        art: coverURL(art), chart: chart,
        count: Int(row.str(source == .wy ? "trackCount" : "track_count")) ?? 0,
        plays: Int(row.str(source == .wy ? "playCount" : "total_play_count")) ?? 0)
    }
    return PlaylistPage(
      items: shelves, rawCount: items.count, page: page,
      total: Int(obj.str("total")), more: obj["more"] as? Bool)
  }

  static func collections(_ source: ShelfSource, topic: Int, page: Int) async throws -> PlaylistPage
  {
    guard source.topics.indices.contains(topic), page >= 0, page <= Int.max / PlaylistPage.size
    else {
      throw Problem("歌单分类或页码无效。")
    }
    let offset = page * PlaylistPage.size
    // Audius does not return a total. Overlap by one row to confirm the next page exists.
    let limit = source == .audius ? PlaylistPage.size + 1 : PlaylistPage.size
    let data: Data
    switch source {
    case .kw, .kg, .tx:
      let target = try PlatformCatalog.lists(source, topic: topic, page: page)
      data = try await request(target.url, target.params)
    case .wy:
      data = try await request(
        "https://music.163.com/api/playlist/list",
        [
          "cat": source.topics[topic], "order": "hot", "limit": String(limit),
          "offset": String(offset),
        ])
    case .audius:
      data = try await request(
        "https://api.audius.co/v1/playlists/trending",
        [
          "time": ShelfSource.periods[topic], "app_name": "Miyuvo", "limit": String(limit),
          "offset": String(offset),
        ])
    }
    return try shelfPage(data, source: source, page: page)
  }

  static func charts(_ source: ShelfSource) async throws -> [Shelf] {
    if source == .audius {
      let labels = [
        "Chill": "舒缓", "Ambient": "氛围", "Jazz": "爵士", "Tropical House": "热带舞曲", "Electronic": "电子",
        "Classical": "古典",
      ]
      return ([Mix.sunset] + Mix.all).map {
        Shelf(
          source: .audius, key: "genre:" + $0.genre, title: (labels[$0.genre] ?? $0.genre) + "榜",
          subtitle: "Audius · 本周", art: $0.id, chart: true)
      }
    }
    if source != .wy {
      let target = try PlatformCatalog.charts(source)
      return try shelves(await request(target.url, target.params), source: source, chart: true)
    }
    let data = try await request("https://music.163.com/api/toplist")
    let home = Set(Shelf.highlights(.wy).map(\.id))
    return try shelves(data, source: .wy, chart: true).filter { !home.contains($0.id) }
  }

  static func neteaseSongs(_ rows: [Fields]) -> [Song] {
    rows.compactMap { row in
      guard let album = (row["album"] ?? row["al"]) as? Fields,
        let artists = (row["artists"] ?? row["ar"]) as? [Fields],
        !row.str("name").isEmpty, !row.str("id").isEmpty
      else { return nil }
      let art = album.str("picUrl")
      var song = LX.song(
        source: "wy", name: row.str("name"),
        artist: artists.map { $0.str("name") }.joined(separator: "、"),
        duration: (Double(row.str("duration")) ?? Double(row.str("dt")) ?? 0) / 1000,
        meta: [
          "songId": row["id"] ?? row.str("id"), "albumId": album.str("id"),
          "albumName": album.str("name"), "picUrl": art.isEmpty ? "" : coverURL(art, size: 300),
        ])
      song.trackNumber = Int(row.str("no")).flatMap { $0 > 0 ? $0 : nil }
      song.discNumber = Int(row.str("disc").filter(\.isNumber))
      song.albumArtist = (album["artist"] as? Fields)?.str("name")
      if let ms = Double(album.str("publishTime")) ?? Double(row.str("publishTime")),
        (0...1e13).contains(ms), ms > 0
      {
        song.releaseYear = Calendar.current.component(
          .year, from: Date(timeIntervalSince1970: ms / 1000))
      }
      return song
    }
  }

  static func tracks(_ shelf: Shelf) async throws -> [Song] {
    try await loadShelf(shelf).songs
  }

  static func loadShelf(
    _ shelf: Shelf, preview: Bool = false,
    fetch: (String, [String: String]) async throws -> Data = { try await request($0, $1) }
  ) async throws -> (songs: [Song], total: Int) {
    try Task.checkCancellation()
    let items: [Song]
    var total = shelf.count
    if shelf.source != .wy && shelf.source != .audius {
      return try await PlatformCatalog.tracks(shelf, preview: preview, fetch: fetch)
    }
    if shelf.source == .wy {
      let detail: Fields
      do {
        let data = try await fetch(
          "https://music.163.com/api/v6/playlist/detail",
          ["id": shelf.key, "n": preview ? "3" : "1000"])
        guard
          let playlist = (try JSONSerialization.jsonObject(with: data) as? Fields)?["playlist"]
            as? Fields
        else { throw Problem("此歌单暂时无法访问。") }
        detail = playlist
        total = Int(playlist.str("trackCount")) ?? shelf.count
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        try Task.checkCancellation()
        // Older responses can contain only the preview, even in their trackCount.
        let data = try await fetch("https://music.163.com/api/playlist/detail", ["id": shelf.key])
        guard
          let result = (try JSONSerialization.jsonObject(with: data) as? Fields)?["result"]
            as? Fields
        else { throw Problem("此歌单暂时无法访问。") }
        detail = result
      }
      let ids = (detail["trackIds"] as? [Fields] ?? []).map { $0.str("id") }
      total = max(total, ids.count)
      let embedded = neteaseSongs(detail["tracks"] as? [Fields] ?? [])
      if preview && !embedded.isEmpty { return (Array(embedded.prefix(3)), total) }
      items = try await completePlaylist(ids: ids, embedded: embedded) { batch in
        let data = try await fetch(
          "https://music.163.com/api/song/detail", ["ids": "[" + batch.joined(separator: ",") + "]"]
        )
        guard
          let rows = (try JSONSerialization.jsonObject(with: data) as? Fields)?["songs"]
            as? [Fields]
        else { throw Problem("暂时无法读取歌曲信息。") }
        return neteaseSongs(rows)
      }
    } else {
      var params = ["limit": preview ? "3" : "100", "app_name": "Miyuvo"]
      var path = "tracks/trending"
      if shelf.key.hasPrefix("time:") {
        params["time"] = String(shelf.key.dropFirst(5))
      } else if shelf.key.hasPrefix("genre:") {
        params["genre"] = String(shelf.key.dropFirst(6))
        params["time"] = "week"
      } else {
        path = "playlists/" + shelf.key + "/tracks"
      }
      items = try audiusSongs(await fetch("https://api.audius.co/v1/" + path, params))
    }
    var seen = Set<String>()
    let songs = items.filter { seen.insert($0.id).inserted }
    guard !songs.isEmpty else { throw Problem("暂时没有公开可用的曲目。") }
    return (songs, max(total, songs.count))
  }

  // The playlist's trackIds define the order. Embedded tracks and song-detail
  // responses can both be incomplete or in a different order.
  private static func completePlaylist(
    ids: [String], embedded: [Song], fetch: ([String]) async throws -> [Song]
  ) async throws -> [Song] {
    var seen = Set<String>()
    let ordered = ids.filter { id in
      guard let value = Int64(id), value > 0, String(value) == id else { return false }
      return seen.insert(id).inserted
    }
    guard !ordered.isEmpty else { return embedded }
    var songs = Dictionary(embedded.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let missing = ordered.filter { songs["wy:" + $0] == nil }
    let batchSize = 100
    for start in stride(from: 0, to: missing.count, by: batchSize) {
      try Task.checkCancellation()
      let batch = Array(missing[start...].prefix(batchSize))
      do {
        let extra = try await fetch(batch)
        for song in extra where songs[song.id] == nil { songs[song.id] = song }
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        try Task.checkCancellation()
        // Keep the usable part of the playlist and let the detail view offer a retry.
        if songs.isEmpty { throw error }
        break
      }
    }
    try Task.checkCancellation()
    return ordered.compactMap { songs["wy:" + $0] }
  }
}

@Observable @MainActor final class Discovery {
  var source: ShelfSource = .wy
  private(set) var topic = 0
  var sortByPlays = false { didSet { persist() } }
  var chartFilter = "" { didSet { persist() } }
  @ObservationIgnored private var defaults: UserDefaults?
  @ObservationIgnored private var switching = false
  func configure(_ defaults: UserDefaults?) {
    self.defaults = defaults
    for item in ShelfSource.allCases {
      guard let value = defaults?.dictionary(forKey: "browse-" + item.key) else { continue }
      let category = value["topic"] as? Int ?? 0
      saved[item] = (
        item.topics.indices.contains(category) ? category : 0,
        min(10000, max(0, value["page"] as? Int ?? 0)), value["filter"] as? String ?? "", [:],
        value["sort"] as? Bool ?? false
      )
    }
    if let item = saved[source] {
      switching = true
      (topic, page, chartFilter, lastCard, sortByPlays) = item
      switching = false
    }
  }
  private func persist() {
    guard !switching else { return }
    defaults?.set(
      ["topic": topic, "page": page, "filter": chartFilter, "sort": sortByPlays],
      forKey: "browse-" + source.key)
  }
  var lastCard: [Page: String] = [:]
  private(set) var page = 0
  var revision = 0
  private(set) var playlistPage: PlaylistPage?
  var playlists: [Shelf] { playlistPage?.items ?? [] }
  var charts: [Shelf] = []
  var previews: [String: [Song]] = [:]
  var fullCharts = [String: [Song]]()
  var browsingError: String?
  var chartError: String?
  private var loaded: String?
  private var chartSource: ShelfSource?
  private var previewTime: Date?
  var query: String { "\(source.rawValue)-\(topic)-\(page)-\(revision)" }

  private var saved = [ShelfSource: (Int, Int, String, [Page: String], Bool)]()
  func refresh() {
    revision += 1
    loaded = nil
    chartSource = nil
    previewTime = nil
    fullCharts = [:]
    browsingError = nil
    chartError = nil
  }
  func select(_ next: ShelfSource) {
    guard next != source else { return }
    switching = true
    defer { switching = false }
    saved[source] = (topic, page, chartFilter, lastCard, sortByPlays)
    source = next
    clear()
    (topic, page, chartFilter, lastCard, sortByPlays) = saved[next] ?? (0, 0, "", [:], false)
  }
  var pageDescription: String {
    if let total = playlistPage?.totalPages {
      return "第 \(page + 1) 页，共 \(total) 页"
    }
    if let result = playlistPage { return "第 \(page + 1) 页 · 本页 \(result.items.count) 个歌单" }
    return "第 \(page + 1) 页"
  }
  func turnPage(_ direction: Int) {
    guard (direction == -1 && page > 0) || (direction == 1 && playlistPage?.hasMore == true) else {
      return
    }
    page += direction
    persist()
    resetLists()
  }
  private func resetLists() {
    playlistPage = nil
    loaded = nil
    browsingError = nil
    lastCard[.browse] = nil
  }
  func selectTopic(_ index: Int) {
    guard source.topics.indices.contains(index), topic != index else { return }
    topic = index
    page = 0
    persist()
    resetLists()
  }
  func clear() {
    lastCard = [:]
    revision += 1
    resetLists()
    charts = []
    fullCharts = [:]
    previews = [:]
    chartSource = nil
    previewTime = nil
    chartError = nil
  }
  func loadLists(home: Bool) async {
    let ticket = query
    let index = home ? 0 : topic
    let p = home ? 0 : page
    let key = "\(source.rawValue)-\(index)-\(p)"
    if key == loaded { return }
    if loaded != nil { playlistPage = nil }
    loaded = nil
    browsingError = nil
    do {
      let result = try await Catalog.collections(source, topic: index, page: p)
      guard ticket == query, !Task.isCancelled else { return }
      if !home, let count = result.totalPages, p >= count {
        page = count - 1
        return
      }
      playlistPage = result
      if result.items.isEmpty { browsingError = "这一页暂时没有歌单。" } else { loaded = key }
    } catch { if ticket == query && !Task.isCancelled { browsingError = "歌单加载失败，请检查网络后重试。" } }
  }
  func loadCharts() async {
    if chartSource == source { return }
    let ticket = query
    chartError = nil
    do {
      let result = try await Catalog.charts(source)
      guard ticket == query, !Task.isCancelled else { return }
      if result.isEmpty {
        chartError = "暂无更多榜单。"
        return
      }
      charts = result
      chartSource = source
    } catch { if ticket == query && !Task.isCancelled { chartError = "更多榜单暂时无法加载。" } }
  }
  func updatePreview(_ shelf: Shelf, songs: [Song]) {
    if source == shelf.source && Shelf.highlights(source).contains(where: { $0.id == shelf.id }) {
      fullCharts[shelf.id] = songs
      previews[shelf.id] = Array(songs.prefix(3))
    }
  }
  func highlights() async {
    let ticket = query
    let cards = Shelf.highlights(source)
    if let time = previewTime, Date().timeIntervalSince(time) < 600, previews.count == cards.count {
      return
    }
    await withTaskGroup(of: (String, [Song]).self) { group in
      for card in cards {
        group.addTask {
          guard let result = try? await Catalog.loadShelf(card, preview: true)
          else { return (card.id, []) }
          return (card.id, Array(result.songs.prefix(3)))
        }
      }
      for await (key, songs) in group {
        guard ticket == query, !Task.isCancelled else { return }
        previews[key] = songs
      }
    }
    if ticket == query && !Task.isCancelled && previews.values.allSatisfy({ !$0.isEmpty }) {
      previewTime = Date()
    }
  }
}
