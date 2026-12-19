import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Problem: LocalizedError {
  let errorDescription: String?
  init(_ text: String) { errorDescription = text }
}

func clock(_ seconds: Double) -> String {
  let t = seconds.isFinite ? Int(min(1e9, max(0, seconds))) : 0
  return String(format: "%d:%02d", t / 60, t % 60)
}

struct Song: Identifiable, Codable, Equatable {
  var id: String
  var name: String
  var artist: String
  var album: String
  var art: String
  var duration: Double
  var url: URL?
  var source: String
  var meta: String? = nil
  var trackNumber: Int?
  var discNumber: Int?
  var releaseYear: Int?
  var albumArtist: String?
  var genre: String?
  var albumOwner: String { albumArtist?.isEmpty == false ? albumArtist! : artist }
  func precedes(_ next: Song) -> Bool {
    guard album == next.album, !album.isEmpty, album != "本地音乐", albumOwner == next.albumOwner else {
      return false
    }
    guard let n = trackNumber, let m = next.trackNumber else { return true }
    return discNumber == next.discNumber
      ? m == n + 1 : (next.discNumber ?? 1) == (discNumber ?? 1) + 1 && m == 1
  }
  var coverSeed: String { album.isEmpty ? name : album }
  var live: Bool { source == "radio" }
  var local: Bool { source == "local" }
  var needsSource: Bool { meta != nil }
  var supportsDownload: Bool { !local && !live && (needsSource || source == "audius") }
}

struct Mix: Identifiable, Hashable {
  let id: String
  let name: String
  let label: String
  let genre: String
  static let scenes = [
    Mix(id: "pool", name: "清晨", label: "轻快与明亮", genre: "Tropical House"),
    Mix(id: "mist", name: "专注", label: "空间与留白", genre: "Ambient"),
    Mix(id: "piano", name: "阅读", label: "弦乐与钢琴", genre: "Classical"),
    Mix(id: "jazz", name: "咖啡", label: "松弛的午后", genre: "Jazz"),
    Mix(id: "sunset", name: "雨天", label: "舒缓节拍", genre: "Chill"),
    Mix(id: "moon", name: "深夜", label: "电子漫游", genre: "Electronic"),
    Mix(id: "sleep", name: "睡眠", label: "放松与安静", genre: "Ambient"),
  ]
  static let sunset = Mix(id: "sunset", name: "日落之后", label: "舒缓节拍，陪你从黄昏听到入夜", genre: "Chill")
  static let all = [
    Mix(id: "mist", name: "山间薄雾", label: "Ambient", genre: "Ambient"),
    Mix(id: "jazz", name: "黑胶俱乐部", label: "Jazz", genre: "Jazz"),
    Mix(id: "pool", name: "海岸假日", label: "Tropical House", genre: "Tropical House"),
    Mix(id: "moon", name: "午夜漫游", label: "Electronic", genre: "Electronic"),
    Mix(id: "piano", name: "琴键与光", label: "Classical", genre: "Classical"),
  ]
}

enum Provider: String, CaseIterable, Identifiable {
  case all = "综合"
  case wy = "网易云"
  case kw = "酷我"
  case tx = "QQ音乐"
  case kg = "酷狗"
  case audius = "Audius"
  case library = "我的音乐"
  var id: Self { self }
  static let online = allCases.filter { $0 != .all && $0 != .library }
  static func platform(of song: Song) -> Provider {
    switch song.source {
    case "kw": return .kw
    case "tx": return .tx
    case "kg": return .kg
    case "wy": return .wy
    case "audius": return .audius
    default: return song.needsSource ? .wy : .library
    }
  }
}

typealias Fields = [String: Any]
extension Dictionary where Key == String, Value == Any {
  func str(_ key: String) -> String {
    (self[key] as? String) ?? (self[key] as? NSNumber)?.stringValue ?? ""
  }
}

enum Catalog {
  static let stations = [
    ("groovesalad", "Groove Salad", "舒缓节拍", "mist"),
    ("sonicuniverse", "Sonic Universe", "现代爵士", "jazz"),
    ("bossa", "Bossa Beyond", "巴萨诺瓦", "pool"),
    ("deepspaceone", "Deep Space One", "深空氛围", "moon"),
    ("folkfwd", "Folk Forward", "独立民谣", "piano"),
    ("beatblender", "Beat Blender", "深夜浩室", "sunset"),
    ("indiepop", "Indie Pop Rocks!", "独立流行", "pool"),
    ("dronezone", "Drone Zone", "环境音乐", "mist"),
    ("secretagent", "Secret Agent", "电影配乐", "jazz"),
    ("vaporwaves", "Vaporwaves", "蒸汽波", "moon"),
  ].map { id, name, genre, art in
    Song(
      id: "fm:" + id, name: name, artist: genre, album: "SomaFM", art: art, duration: 0,
      url: URL(string: "https://api.somafm.com/\(id).pls"), source: "radio")
  }

  static func request(_ base: String, _ params: [String: String] = [:], session: URLSession? = nil)
    async throws -> Data
  {
    guard var parts = URLComponents(string: base) else { throw URLError(.badURL) }
    if !params.isEmpty { parts.queryItems = params.map { URLQueryItem(name: $0, value: $1) } }
    guard let url = parts.url else { throw URLError(.badURL) }
    let shared = await AppNetwork.shared.session
    let (data, response) = try await (session ?? shared).data(
      for: URLRequest(url: url, timeoutInterval: 14))
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw Problem("曲库暂时无法访问，请稍后重试。")
    }
    return data
  }

  static func streams(_ song: Song) async throws -> [URL] {
    guard let url = song.url else { throw URLError(.badURL) }
    if !song.live { return [url] }
    let data = try await request(url.absoluteString)
    let urls = String(decoding: data, as: UTF8.self).components(separatedBy: .newlines).compactMap {
      line -> URL? in
      guard line.hasPrefix("File"), let eq = line.firstIndex(of: "="),
        let url = URL(string: String(line[line.index(after: eq)...])), url.scheme == "https"
      else { return nil }
      return url
    }
    guard !urls.isEmpty else { throw Problem("电台没有可用线路。") }
    return urls
  }

  static func audius(query: String = "", mix: Mix? = nil, session: URLSession? = nil) async throws
    -> [Song]
  {
    var params = ["limit": "30", "app_name": "Miyuvo"]
    if let mix { params["genre"] = mix.genre }
    if !query.isEmpty { params["query"] = query }
    let data = try await request(
      "https://api.audius.co/v1/tracks/" + (query.isEmpty ? "trending" : "search"), params,
      session: session)
    return try audiusSongs(data, fallback: mix?.id ?? "jazz")
  }

  static func audiusSongs(_ data: Data, fallback: String = "jazz") throws -> [Song] {
    guard let rows = (try JSONSerialization.jsonObject(with: data) as? Fields)?["data"] as? [Fields]
    else { throw Problem("Audius 返回了无法识别的数据。") }
    return rows.compactMap { row -> Song? in
      let id = row.str("id")
      guard !id.isEmpty, row["is_streamable"] as? Bool == true,
        row["is_stream_gated"] as? Bool != true,
        row["is_explicit"] as? Bool != true, let user = row["user"] as? Fields
      else { return nil }
      let art = (row["artwork"] as? Fields)?.str("480x480") ?? ""
      return Song(
        id: "au:" + id, name: row.str("title"), artist: user.str("name"), album: row.str("genre"),
        art: art.isEmpty ? fallback : coverURL(art), duration: Double(row.str("duration")) ?? 0,
        url: URL(string: "https://api.audius.co/v1/tracks/\(id)/stream?app_name=Miyuvo"),
        source: "audius", releaseYear: Int(row.str("release_date").prefix(4)),
        genre: row.str("genre"))
    }
  }

  static func search(_ query: String, in provider: Provider, session: URLSession? = nil)
    async throws -> [Song]
  {
    switch provider {
    case .all:
      return try await combinedSearch { try await search(query, in: $0, session: session) }
    case .tx, .kg:
      return try await PlatformCatalog.search(query, provider: provider, session: session)
    case .library: return []
    case .audius: return try await audius(query: query, session: session)
    case .kw:
      let data = try await request(
        "https://search.kuwo.cn/r.s",
        [
          "all": query, "ft": "music", "rn": "40", "pn": "0", "rformat": "json", "encoding": "utf8",
          "client": "kt", "itemset": "web_2013", "vipver": "1", "show_copyright_off": "1",
        ], session: session)
      let obj = try JSONSerialization.jsonObject(with: data, options: .json5Allowed) as? Fields
      return (obj?["abslist"] as? [Fields] ?? []).compactMap { row in
        let id = row.str("MUSICRID").replacingOccurrences(of: "MUSIC_", with: "")
        guard !id.isEmpty else { return nil }
        let path = row.str("web_albumpic_short")
        let art = path.isEmpty ? "jazz" : "https://img4.kuwo.cn/star/albumcover/" + path
        func clean(_ k: String) -> String {
          row.str(k).replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(
            of: "&apos;", with: "'"
          ).replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(
              of: "&amp;", with: "&")
        }
        return LX.song(
          source: "kw", name: clean("NAME"), artist: clean("ARTIST"),
          duration: Double(row.str("DURATION")) ?? 0,
          meta: [
            "songId": Int(id) as Any? ?? id, "albumId": row.str("ALBUMID"),
            "albumName": clean("ALBUM"), "picUrl": art,
          ])
      }
    case .wy:
      let data = try await request(
        "https://music.163.com/api/search/get/web",
        ["s": query, "type": "1", "limit": "40", "offset": "0"], session: session)
      let obj = try JSONSerialization.jsonObject(with: data) as? Fields
      let list = (obj?["result"] as? Fields)?["songs"] as? [Fields] ?? []
      return neteaseSongs(list)
    }
  }
}

enum LocalFiles {
  static let types = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "flac", "alac", "caf", "mp4"]
  static let root = URL.applicationSupportDirectory.appending(
    path: "Miyuvo", directoryHint: .isDirectory)
  static let covers = URL.cachesDirectory.appending(
    path: "Miyuvo/Artwork", directoryHint: .isDirectory)

  static func scan(_ urls: [URL]) async -> [Song] {
    var songs = [Song]()
    var seen = Set<URL>()
    for url in urls {
      var files = [url]
      if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
        let walk = FileManager.default.enumerator(
          at: url, includingPropertiesForKeys: nil,
          options: [.skipsHiddenFiles, .skipsPackageDescendants])
        files = (walk?.allObjects as? [URL] ?? []).sorted { $0.path < $1.path }
      }
      for entry in files where types.contains(entry.pathExtension.lowercased()) {
        let file = URL(fileURLWithPath: entry.resolvingSymlinksInPath().standardizedFileURL.path)
        guard seen.insert(file).inserted else { continue }
        if Task.isCancelled { return songs }
        let asset = AVURLAsset(url: file)
        guard let duration = try? await asset.load(.duration).seconds, duration.isFinite,
          duration > 0,
          let tracks = try? await asset.loadTracks(withMediaType: .audio), !tracks.isEmpty
        else { continue }
        var song = Song(
          id: file.absoluteString, name: file.deletingPathExtension().lastPathComponent,
          artist: "未知艺人", album: "本地音乐", art: "",
          duration: duration, url: file, source: "local")
        for item in (try? await asset.load(.commonMetadata)) ?? [] {
          if item.commonKey == .commonKeyArtwork, let data = try? await item.load(.dataValue),
            let art = saveCover(data)
          {
            song.art = art
          } else if let text = try? await item.load(.stringValue), !text.isEmpty {
            switch item.commonKey {
            case .commonKeyTitle: song.name = text
            case .commonKeyArtist: song.artist = text
            case .commonKeyAlbumName: song.album = text
            default: break
            }
          }
        }
        for item in (try? await asset.load(.metadata)) ?? [] {
          guard let key = item.identifier?.rawValue.lowercased() else { continue }
          let tag = String(key.split(separator: "/").last ?? "")
          guard
            [
              "trkn", "trck", "disk", "tpos", "aart", "tpe2", "tcon", "©gen", "©day", "tyer",
              "tdrc", "albumartist", "genre", "date", "tracknumber", "discnumber",
            ].contains(tag)
          else { continue }
          let text = (try? await item.load(.stringValue)) ?? ""
          var number = Int(text.prefix(while: { $0.isNumber }))
          if ["trkn", "disk"].contains(tag), let bytes = try? await item.load(.dataValue),
            bytes.count >= 4
          {
            number = Int(bytes[2]) * 256 + Int(bytes[3])
          }
          if let value = number, value > 0, value < 10000 {
            if ["trkn", "trck", "tracknumber"].contains(tag) { song.trackNumber = value }
            if ["disk", "tpos", "discnumber"].contains(tag) { song.discNumber = value }
          }
          if ["aart", "tpe2", "albumartist"].contains(tag), !text.isEmpty {
            song.albumArtist = text
          }
          if ["tcon", "©gen", "genre"].contains(tag), !text.isEmpty { song.genre = text }
          if ["tyer", "tdrc", "©day", "date"].contains(tag) {
            song.releaseYear = Int(text.prefix(4))
          }
        }
        songs.append(song)
      }
    }
    return songs
  }
  static func saveCover(_ data: Data) -> String? {
    let key = data.reduce(UInt64(14_695_981_039_346_656_037)) {
      ($0 ^ UInt64($1)) &* 1_099_511_628_211
    }
    let url = covers.appendingPathComponent("\(key).jpg")
    if FileManager.default.fileExists(atPath: url.path) { return url.path }
    try? FileManager.default.createDirectory(at: covers, withIntermediateDirectories: true)
    let options =
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: 720,
      ] as CFDictionary
    guard let src = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(src, 0, options),
      let dest = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest) ? url.path : nil
  }
}
