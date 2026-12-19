import Foundation

// The wire format deliberately cannot represent local paths, stream URLs or arbitrary source metadata.
struct SharedTrack: Codable, Equatable {
  let source: String
  let key: String
  let name: String
  let artist: String
  let album: String
  let duration: Double
  let fields: [String: String]
  static let permitted = [
    "songId", "albumId", "hash", "mid", "mediaId", "copyrightId", "strMediaMid", "songmid",
  ]
  static func token(_ s: String) -> Bool {
    !s.isEmpty && s.utf8.count <= 160
      && s.utf8.allSatisfy {
        (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
          || [45, 95, 46].contains($0)
      }
  }
  static func plain(_ s: String) -> Bool {
    s.utf8.count < 2048 && !s.contains("://") && !s.hasPrefix("/") && !s.contains("/Users/")
      && !s.contains("/Volumes/")
  }
  var id: String { (source == "audius" ? "au" : source) + ":" + key }
  var valid: Bool {
    ["audius", "wy", "kw", "kg", "mg", "tx"].contains(source) && Self.token(key)
      && [name, artist, album].allSatisfy(Self.plain) && (0...86400).contains(duration)
      && fields.allSatisfy { Self.permitted.contains($0.key) && Self.token($0.value) }
  }
  init?(_ song: Song) {
    guard !song.local, !song.live, let split = song.id.firstIndex(of: ":") else { return nil }
    source = song.source
    key = String(song.id[song.id.index(after: split)...])
    name = song.name
    artist = song.artist
    album = song.album
    duration = song.duration
    var values = [String: String]()
    if let text = song.meta,
      let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? Fields
    {
      let meta = obj["meta"] as? Fields ?? obj
      for k in Self.permitted where Self.token(meta.str(k)) { values[k] = meta.str(k) }
    }
    fields = values
    guard valid, id == song.id else { return nil }
  }
  var song: Song {
    if source == "audius" {
      return Song(
        id: id, name: name, artist: artist, album: album, art: "jazz", duration: duration,
        url: URL(string: "https://api.audius.co/v1/tracks/" + key + "/stream?app_name=Miyuvo"),
        source: source)
    }
    var meta: Fields = fields
    meta["albumName"] = album
    if source == "kg" {
      meta["hash"] = key
      meta["songId"] = fields["songId"] ?? key
    } else {
      meta["songId"] = key
    }
    return LX.song(source: source, name: name, artist: artist, duration: duration, meta: meta)
  }
}

struct SharedList: Codable, Equatable {
  let id: String
  let name: String
  let tracks: [SharedTrack]
  static func validID(_ s: String) -> Bool {
    s.utf8.count < 256
      && s.split(separator: ":", omittingEmptySubsequences: false).allSatisfy {
        SharedTrack.token(String($0))
      }
  }
}
struct SharedPosition: Codable, Equatable {
  let track: SharedTrack
  let elapsed: Int
}
struct SharedLibrary: Codable, Equatable, Identifiable {
  var format = 1
  let id: UUID
  let lists: [SharedList]
  let likes: [SharedTrack]
  let position: SharedPosition?
  var label: String { String(id.uuidString.prefix(8)) }
  var valid: Bool {
    format == 1 && Set(lists.map(\.id)).count == lists.count
      && lists.allSatisfy {
        SharedList.validID($0.id) && SharedTrack.plain($0.name) && $0.tracks.allSatisfy(\.valid)
      } && likes.allSatisfy(\.valid)
      && (position.map { $0.track.valid && (0...86400).contains($0.elapsed) } ?? true)
  }
  init(id: UUID, data: CollectionData, position: SharedPosition? = nil) {
    self.id = id
    self.position = position
    likes = data.likes.compactMap(SharedTrack.init)
    lists = data.lists.compactMap { list in
      guard list.rule == nil, SharedList.validID(list.id), SharedTrack.plain(list.name) else {
        return nil
      }
      let tracks = list.songs.compactMap(SharedTrack.init)
      return tracks.isEmpty ? nil : SharedList(id: list.id, name: list.name, tracks: tracks)
    }
  }
  // Apply additions since the last accepted snapshot. Deletions and local ordering stay local.
  func integrate(_ data: inout CollectionData, since previous: Membership) -> Int {
    func additions(_ tracks: [SharedTrack], _ current: [Song], _ old: [String]) -> [Song] {
      var seen = Set(current.map(\.id) + old)
      return tracks.filter { seen.insert($0.id).inserted }.map(\.song)
    }
    let added = additions(likes, data.likes, previous.likes)
    data.likes += added
    var count = added.count
    for list in lists {
      let index = data.lists.firstIndex { $0.id == list.id }
      if let index, data.lists[index].rule != nil { continue }
      let extra = additions(
        list.tracks, index.map { data.lists[$0].songs } ?? [], previous.lists[list.id] ?? [])
      if extra.isEmpty { continue }
      if let index {
        data.lists[index].songs += extra
      } else {
        data.lists.append(Playlist(id: list.id, name: list.name, songs: extra))
      }
      count += extra.count
    }
    return count
  }
  var membership: Membership {
    Membership(
      likes: likes.map(\.id),
      lists: Dictionary(uniqueKeysWithValues: lists.map { ($0.id, $0.tracks.map(\.id)) }))
  }
  struct Membership: Codable, Equatable {
    var likes = [String]()
    var lists = [String: [String]]()
  }
  static func exchange(_ folder: URL, local: Self) async throws -> [Self] {
    guard folder.isFileURL,
      try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true, local.valid
    else { throw Problem("共享文件夹不可用或资料库格式异常。") }
    let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey]
    let prefix = "Miyuvo-"
    let dest = folder.appending(component: prefix + local.id.uuidString + ".json")
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let bytes = try encoder.encode(local)
    let limit = 32 * 1024 * 1024
    guard bytes.count <= limit else { throw Problem("同步资料超过 32 MB 上限。") }
    let files = try FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: Array(keys))
    var devices = [Self]()
    var remaining = limit * 3
    var needsWrite = true
    for file in files where file.lastPathComponent.hasPrefix(prefix) && file.pathExtension == "json"
    {
      try Task.checkCancellation()
      guard
        let device = UUID(
          uuidString: String(file.deletingPathExtension().lastPathComponent.dropFirst(prefix.count))
        )
      else { continue }
      let props = try file.resourceValues(forKeys: keys)
      guard props.isRegularFile == true, props.isSymbolicLink == false, let size = props.fileSize,
        size <= limit, size <= remaining, devices.count < 32
      else { throw Problem("请检查共享目录中的文件大小、类型及设备数量。") }
      remaining -= size
      let raw = try Data(contentsOf: file)
      let remote = try JSONDecoder().decode(Self.self, from: raw)
      guard remote.id == device, remote.valid else { throw Problem("共享资料格式异常，已停止本轮同步。") }
      if device == local.id { needsWrite = raw != bytes } else { devices.append(remote) }
    }
    try Task.checkCancellation()
    if needsWrite { try bytes.write(to: dest, options: .atomic) }
    return devices.sorted { $0.label < $1.label }
  }
}
