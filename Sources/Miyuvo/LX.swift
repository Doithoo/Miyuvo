import Foundation
import SQLite3
import zlib

struct Playlist: Identifiable, Codable, Equatable {
  var id = UUID().uuidString
  var name: String
  var songs: [Song] = []
  var rule: SmartRule? = nil
  var pinned: Bool?
  var folder: String?
  var artwork: String?
  var following: Shelf?
  var remoteIDs: Set<String>?
}

struct Script: Codable, Identifiable, Equatable {
  var id: String
  var name: String
  var script: String
  var origin: SourceOrigin?

  func scriptInfo(_ code: String) -> [String: String] {
    var info = [
      "name": name, "rawScript": code, "version": "", "author": "", "homepage": "",
      "description": "",
    ]
    for line in code.prefix(4096).split(whereSeparator: \.isNewline) {
      let parts = line.trimmingCharacters(in: CharacterSet(charactersIn: " /*\t")).split(
        maxSplits: 1, whereSeparator: \.isWhitespace)
      if parts.count == 2, parts[0].hasPrefix("@") {
        let key = String(parts[0].dropFirst())
        if key != "rawScript", info[key] != nil { info[key] = String(parts[1]) }
      }
    }
    return info
  }

  func decoded() throws -> String {
    guard script.hasPrefix("gz_") else { return script }
    guard let data = Data(base64Encoded: String(script.dropFirst(3))) else {
      throw Problem("脚本编码无效。")
    }
    var size = uLong(4 * 1024 * 1024)
    var bytes = [UInt8](repeating: 0, count: Int(size))
    let status = data.withUnsafeBytes { raw in
      uncompress(&bytes, &size, raw.bindMemory(to: Bytef.self).baseAddress, uLong(data.count))
    }
    guard status == Z_OK else { throw Problem("脚本解压失败或超过 4 MB。") }
    return String(decoding: bytes.prefix(Int(size)), as: UTF8.self)
  }
}

enum LX {
  static let directory = URL.applicationSupportDirectory.appending(path: "lx-music-desktop/LxDatas")
  static let sourceFile = directory.appending(path: "user_api.json")
  static func sources(at url: URL = sourceFile) throws -> [Script] {
    guard url.isFileURL else { throw Problem("请选择本地音源文件。") }
    let identity = SourceOrigin.Identity(url)
    let data = try Data(contentsOf: url)
    if url.pathExtension.lowercased() == "js", let script = String(data: data, encoding: .utf8) {
      return [
        Script(
          id: UUID().uuidString, name: url.deletingPathExtension().lastPathComponent,
          script: script,
          origin: .local(path: url.path, identity: identity)
        )
      ]
    }
    return try sourceList(data).map { entry in
      guard !entry.id.hasPrefix("link-") else { throw Problem("列表包含保留的在线音源标识。") }
      var entry = entry
      entry.origin = .list(path: url.path)
      return entry
    }
  }

  static func sourceList(_ data: Data) throws -> [Script] {
    struct Entry: Decodable {
      let id: String
      let name: String
      let script: String
    }
    struct File: Decodable { var userApis: [Entry] }
    return try JSONDecoder().decode(File.self, from: data).userApis.map {
      Script(id: $0.id, name: $0.name, script: $0.script)
    }
  }

  static func song(source: String, name: String, artist: String, duration: Double, meta: Fields)
    -> Song
  {
    var info = meta
    let songId = meta.str("songId")
    info["name"] = name
    info["singer"] = artist
    info["source"] = source
    info["interval"] = clock(duration)
    info["songmid"] = source == "tx" && !meta.str("mid").isEmpty ? meta["mid"] : meta["songId"]
    info["albumId"] = meta["albumId"]
    info["img"] = meta["picUrl"]
    info["types"] = meta["qualitys"]
    info["_types"] = meta["_qualitys"]
    info["meta"] = meta
    let json = (try? JSONSerialization.data(withJSONObject: info)) ?? Data()
    let pic = meta.str("picUrl").replacingOccurrences(of: "http://", with: "https://")
    return Song(
      id: source + ":" + (source == "kg" ? meta.str("hash") : songId), name: name, artist: artist,
      album: meta.str("albumName"), art: pic, duration: duration, url: nil,
      source: source, meta: String(decoding: json, as: UTF8.self))
  }

  static func lists(at url: URL = directory.appending(path: "lx.data.db")) throws -> [Playlist] {
    var db: OpaquePointer?
    defer { sqlite3_close(db) }
    guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
      throw Problem("没有找到可读取的 LX Music 数据库。")
    }
    let sql = """
      SELECT m.listId,l.name,m.source,m.name,m.singer,m.interval,m.meta
      FROM my_list_music_info m LEFT JOIN my_list l ON l.id=m.listId
      LEFT JOIN my_list_music_info_order o ON m.id=o.musicInfoId AND m.listId=o.listId
      ORDER BY l.position,m.listId,o."order",m.rowid
      """
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
      throw Problem("LX 数据库版本不兼容。")
    }
    defer { sqlite3_finalize(stmt) }
    func field(_ i: Int32) -> String {
      sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
    }
    var result = [Playlist]()
    while true {
      let status = sqlite3_step(stmt)
      if status == SQLITE_DONE { break }
      guard status == SQLITE_ROW else { throw Problem("读取 LX 歌单失败。") }
      guard let meta = try? JSONSerialization.jsonObject(with: Data(field(6).utf8)) as? Fields,
        !meta.str("songId").isEmpty
      else { continue }
      let id = "lx:" + field(0)
      if result.last?.id != id {
        let title = field(1).isEmpty ? (field(0) == "love" ? "我喜欢" : "默认列表") : field(1)
        result.append(Playlist(id: id, name: "LX · " + title))
      }
      let duration = field(5).split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
      result[result.count - 1].songs.append(
        song(source: field(2), name: field(3), artist: field(4), duration: duration, meta: meta))
    }
    return result
  }
}
