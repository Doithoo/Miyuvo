import Foundation

extension Catalog {
  // Preserve each service's ranking and IDs. Do not collapse live versions or alternate recordings.
  static func combinedSearch(_ fetch: @escaping @Sendable (Provider) async throws -> [Song])
    async throws -> [Song]
  {
    try Task.checkCancellation()
    let groups = await withTaskGroup(of: (Provider, [Song]?).self) { group in
      for platform in Provider.online {
        group.addTask { (platform, try? await fetch(platform)) }
      }
      var results = [Provider: [Song]]()
      for await (platform, songs) in group { results[platform] = songs }
      return Provider.online.compactMap { results[$0] }
    }
    try Task.checkCancellation()
    guard !groups.isEmpty else { throw Problem("暂时无法连接在线曲库，请稍后重试。") }
    var seen = Set<String>()
    var result = [Song]()
    for index in 0..<(groups.map(\.count).max() ?? 0) {
      for songs in groups where index < songs.count && seen.insert(songs[index].id).inserted {
        result.append(songs[index])
      }
    }
    return result
  }
}

enum PlatformCatalog {
  typealias Target = (url: String, params: [String: String])
  static var unavailable: Problem { Problem("平台暂时没有返回可用内容，请稍后重试。") }

  static func object(_ data: Data) throws -> Fields {
    guard let root = try JSONSerialization.jsonObject(with: data) as? Fields else {
      throw unavailable
    }
    return root
  }

  private static func qq(_ module: String, _ method: String, _ params: [String: Int]) throws
    -> Target
  {
    let body: Fields = [
      "comm": ["ct": 24, "cv": 0],
      "req_0": ["module": module, "method": method, "param": params] as Fields,
    ]
    let data = try JSONSerialization.data(withJSONObject: body)
    return (
      "https://u.y.qq.com/cgi-bin/musicu.fcg",
      ["format": "json", "data": String(decoding: data, as: UTF8.self)]
    )
  }

  private static func qqData(_ root: Fields) throws -> Fields {
    guard let reply = root["req_0"] as? Fields, reply.str("code") == "0",
      let data = reply["data"] as? Fields
    else { throw unavailable }
    return data
  }

  static func lists(_ source: ShelfSource, topic: Int, page: Int) throws -> Target {
    let size = PlaylistPage.size
    guard source.categories.indices.contains(topic), (0...Int.max / size).contains(page) else {
      throw unavailable
    }
    let tag = source.categories[topic].1
    switch source {
    case .kw:
      let path = tag == 0 ? "getRcmPlayList" : "getTagPlayList"
      var params = ["pn": String(page + 1), "rn": String(size), "order": "hot"]
      if tag != 0 { params["id"] = String(tag) }
      return ("https://wapi.kuwo.cn/api/pc/classify/playlist/" + path, params)
    case .tx:
      return try qq(
        "playlist.PlayListPlazaServer", "get_playlist_by_tag",
        ["id": tag, "sin": page * size, "size": size, "order": 5])
    case .kg:
      return (
        "https://mobiles.kugou.com/api/v3/category/special",
        [
          "categoryid": String(tag), "page": String(page + 1), "pagesize": String(size),
          "sort": "3",
        ]
      )
    default: throw unavailable
    }
  }

  static func charts(_ source: ShelfSource) throws -> Target {
    switch source {
    case .kw: return ("https://wapi.kuwo.cn/api/pc/bang/list", [:])
    case .tx: return ("https://c.y.qq.com/v8/fcg-bin/fcg_myqq_toplist.fcg", ["format": "json"])
    case .kg: return ("https://m.kugou.com/rank/list", ["json": "true"])
    default: throw unavailable
    }
  }

  private static func art(_ value: String) -> String {
    Catalog.coverURL(value.replacingOccurrences(of: "{size}", with: "400"))
  }

  static func shelves(_ bytes: Data, source: ShelfSource, chart: Bool, page: Int) throws
    -> PlaylistPage
  {
    let root = try object(bytes)
    var data = root["data"] as? Fields ?? [:]
    let rows: [Fields]?
    switch (source, chart) {
    case (.kw, true):
      rows = (root["child"] as? [Fields])?.flatMap { $0["child"] as? [Fields] ?? [] }
    case (.kw, false): rows = data["data"] as? [Fields]
    case (.tx, true): rows = data["topList"] as? [Fields]
    case (.tx, false):
      data = try qqData(root)
      rows = data["v_playlist"] as? [Fields]
    case (.kg, true): rows = (root["rank"] as? Fields)?["list"] as? [Fields]
    case (.kg, false): rows = data["info"] as? [Fields]
    default: throw unavailable
    }
    guard let rows else { throw unavailable }
    var seen = Set(chart ? Shelf.highlights(source).map(\.key) : [])
    let items = rows.compactMap { row -> Shelf? in
      let id: String
      let title: String
      let subtitle: String
      let cover: String
      var count = 0
      var plays = 0
      switch source {
      case .kw:
        id = row.str(chart ? "sourceid" : "id")
        title = row.str("name")
        subtitle = row.str(chart ? "pubTime" : "uname")
        cover = row.str(chart ? "pic5" : "img")
        plays = Int(row.str("listencnt")) ?? 0
        count = Int(row.str("total")) ?? 0
      case .tx:
        id = row.str(chart ? "id" : "tid")
        title = row.str(chart ? "topTitle" : "title")
        if chart && (title.contains("MV") || title.contains("有声")) { return nil }
        subtitle = (row["creator_info"] as? Fields)?.str("nick") ?? ""
        cover = row.str(chart ? "picUrl" : "cover_url_medium")
        count = (row["song_ids"] as? [Any])?.count ?? 0
        plays = Int(row.str("access_num")) ?? 0
      case .kg:
        id = row.str(chart ? "rankid" : "specialid")
        title = row.str(chart ? "rankname" : "specialname")
        subtitle = row.str(chart ? "update_frequency" : "username")
        cover = row.str("imgurl")
        count = Int(row.str("songcount")) ?? 0
        plays = Int(row.str("playcount")) ?? 0
      default: return nil
      }
      guard let number = Int(id), number > 0, String(number) == id, !title.isEmpty,
        seen.insert(id).inserted
      else { return nil }
      return Shelf(
        source: source, key: id, title: clean(title),
        subtitle: subtitle.isEmpty ? source.rawValue : clean(subtitle),
        art: art(cover), chart: chart, count: count, plays: plays)
    }
    return PlaylistPage(
      items: items, rawCount: rows.count, page: page, total: Int(data.str("total")), more: nil)
  }

  private static func clean(_ value: String) -> String {
    value.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&nbsp;", with: " ")
      .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
      .replacingOccurrences(of: "&apos;", with: "'").replacingOccurrences(of: "<em>", with: "")
      .replacingOccurrences(of: "</em>", with: "")
  }

  static func search(_ query: String, provider: Provider, session: URLSession?) async throws
    -> [Song]
  {
    switch provider {
    case .tx:
      let root = try object(
        await Catalog.request(
          "https://c.y.qq.com/soso/fcgi-bin/client_search_cp",
          ["w": query, "format": "json", "p": "1", "n": "40"], session: session))
      guard let songs = (root["data"] as? Fields)?["song"] as? Fields,
        let rows = songs["list"] as? [Fields]
      else { throw unavailable }
      return rows.compactMap(qqSong)
    case .kg:
      let root = try object(
        await Catalog.request(
          "https://songsearch.kugou.com/song_search_v2",
          ["keyword": query, "page": "1", "pagesize": "40", "platform": "WebFilter"],
          session: session))
      guard let rows = (root["data"] as? Fields)?["lists"] as? [Fields] else { throw unavailable }
      return rows.compactMap(kugouSong)
    default: throw unavailable
    }
  }

  private static func qqSong(_ row: Fields) -> Song? {
    let album = row["album"] as? Fields
    let albumMid = album?.str("mid") ?? row.str("albummid")
    let mid = row.str("songmid").isEmpty ? row.str("mid") : row.str("songmid")
    let name = row.str("songname").isEmpty ? row.str("name") : row.str("songname")
    let media = (row["file"] as? Fields)?.str("media_mid") ?? row.str("strMediaMid")
    guard let id = Int(row.str("songid")) ?? Int(row.str("id")), id > 0, !mid.isEmpty,
      !name.isEmpty,
      let artists = row["singer"] as? [Fields]
    else { return nil }
    let cover =
      !SharedTrack.token(albumMid)
      ? "" : "https://y.gtimg.cn/music/photo_new/T002R300x300M000" + albumMid + ".jpg"
    return LX.song(
      source: "tx", name: clean(name),
      artist: clean(artists.map { $0.str("name") }.joined(separator: "、")),
      duration: Double(row.str("interval")) ?? 0,
      meta: [
        "songId": id, "mid": mid, "strMediaMid": media, "mediaId": media, "albumMid": albumMid,
        "albumId": album?.str("id") ?? row.str("albumid"),
        "albumName": clean(album?.str("name") ?? row.str("albumname")), "picUrl": cover,
      ])
  }

  private static func kugouSong(_ row: Fields) -> Song? {
    let search = row["FileHash"] != nil
    let hash = row.str(search ? "FileHash" : "hash").uppercased()
    let parts = row.str("filename").components(separatedBy: " - ")
    let name = row.str(search ? "SongName" : "songname")
    let title =
      name.isEmpty
      ? (parts.count > 1 ? parts.dropFirst().joined(separator: " - ") : row.str("filename")) : name
    let singer = row.str(search ? "SingerName" : "h5_author_name")
    let cover = row.str(search ? "Image" : "album_sizable_cover")
    let id = row.str(search ? "Audioid" : "audio_id")
    guard hash.count == 32, hash.allSatisfy(\.isHexDigit), !title.isEmpty else { return nil }
    let hashes = [
      ("128k", hash), ("320k", row.str(search ? "HQFileHash" : "320hash")),
      ("flac", row.str(search ? "SQFileHash" : "sqhash")),
      ("flac24bit", row.str(search ? "ResFileHash" : "hash_high")),
    ]
    var qualities = [[String: String]]()
    var byType = [String: [String: String]]()
    for (type, value) in hashes where value.count == 32 && value.allSatisfy(\.isHexDigit) {
      let entry = ["type": type, "hash": value.uppercased()]
      qualities.append(entry)
      byType[type] = entry
    }
    return LX.song(
      source: "kg", name: clean(title),
      artist: clean(singer.isEmpty && parts.count > 1 ? parts[0] : singer),
      duration: Double(row.str(search ? "Duration" : "duration")) ?? 0,
      meta: [
        "songId": id.isEmpty ? hash : id, "hash": hash, "qualitys": qualities, "_qualitys": byType,
        "albumId": row.str(search ? "AlbumID" : "album_id"),
        "albumName": clean(row.str(search ? "AlbumName" : "album_name")),
        "picUrl": cover.isEmpty ? "" : art(cover),
      ])
  }

  private static func kuwoSong(_ row: Fields) -> Song? {
    guard let id = Int(row.str("id")), id > 0, !row.str("name").isEmpty else { return nil }
    let cover = row.str("albumpic")
    // On charts duration means days on the chart, song_duration is in seconds.
    return LX.song(
      source: "kw", name: clean(row.str("name")), artist: clean(row.str("artist")),
      duration: Double(row.str("song_duration")) ?? Double(row.str("duration")) ?? 0,
      meta: [
        "songId": id, "albumId": row.str("albumid"), "albumName": clean(row.str("album")),
        "picUrl": cover.isEmpty ? "" : art(cover),
      ])
  }

  private static func detail(_ shelf: Shelf, page: Int, offset: Int) throws -> Target {
    guard let number = Int(shelf.key), number > 0 else { throw unavailable }
    switch (shelf.source, shelf.chart) {
    case (.kw, true):
      return (
        "https://kbangserver.kuwo.cn/ksong.s",
        [
          "from": "pc", "fmt": "json", "pn": String(page), "rn": "300", "type": "bang",
          "data": "content", "id": shelf.key,
        ]
      )
    case (.kw, false):
      return (
        "https://nplserver.kuwo.cn/pl.svc",
        [
          "op": "getlistinfo", "pid": shelf.key, "pn": String(page), "rn": "200", "encode": "utf8",
          "keyset": "pl2012", "newver": "1", "vipver": "MUSIC_9.0.5.0_W1",
        ]
      )
    case (.tx, true):
      return (
        "https://c.y.qq.com/v8/fcg-bin/fcg_v8_toplist_cp.fcg",
        ["topid": shelf.key, "format": "json", "song_begin": String(offset), "song_num": "50"]
      )
    case (.tx, false):
      return try qq(
        "music.srfDissInfo.aiDissInfo", "uniform_get_Dissinfo",
        ["disstid": number, "onlysong": 1, "song_begin": offset, "song_num": 200])
    case (.kg, _):
      let path = shelf.chart ? "rank" : "special"
      return (
        "https://mobiles.kugou.com/api/v3/" + path + "/song",
        [path + "id": shelf.key, "page": String(page + 1), "pagesize": "200"]
      )
    default: throw unavailable
    }
  }

  static func tracks(
    _ shelf: Shelf, preview: Bool = false, fetch: (String, [String: String]) async throws -> Data
  )
    async throws -> (songs: [Song], total: Int)
  {
    var total = shelf.count
    var offset = 0
    var songs = [Song]()
    var seen = Set<String>()
    // Limit remote work even when an upstream total is malformed or keeps changing.
    for page in 0..<40 {
      try Task.checkCancellation()
      let target = try detail(shelf, page: page, offset: offset)
      do {
        var params = target.params
        if preview && shelf.chart {
          for key in ["rn", "song_num", "pagesize"] where params[key] != nil { params[key] = "3" }
        }
        let root = try object(await fetch(target.url, params))
        let rows: [Fields]?
        let expected: Int?
        let parse: (Fields) -> Song?
        switch shelf.source {
        case .kw:
          rows = root["musiclist"] as? [Fields]
          expected = Int(root.str(shelf.chart ? "num" : "total"))
          parse = kuwoSong
        case .tx:
          let data = shelf.chart ? root : try qqData(root)
          rows = data["songlist"] as? [Fields]
          expected = Int(data.str("total_song_num"))
          parse = { qqSong($0["data"] as? Fields ?? $0) }
        case .kg:
          let data = root["data"] as? Fields
          rows = data?["info"] as? [Fields]
          expected = Int(data?.str("total") ?? "")
          parse = kugouSong
        default: throw unavailable
        }
        guard let rows, !rows.isEmpty else { break }
        total = expected ?? total
        offset += rows.count
        let before = songs.count
        songs.append(contentsOf: rows.compactMap(parse).filter { seen.insert($0.id).inserted })
        if preview || songs.count == before || offset >= total { break }
      } catch is CancellationError { throw CancellationError() } catch {
        if songs.isEmpty { throw error }
        break
      }
    }
    try Task.checkCancellation()
    guard !songs.isEmpty else { throw unavailable }
    return (songs, max(songs.count, total))
  }
}
