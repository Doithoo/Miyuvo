import CryptoKit
import Foundation
import SQLite3
import zlib

/// A temporary playback file for the lifetime of one AVPlayer item.
final class PlaybackFile: Sendable {
  let url: URL
  init(_ audio: Data) throws {
    url = FileManager.default.temporaryDirectory.appending(path: "Miyuvo-\(UUID().uuidString).mp3")
    try audio.write(to: url, options: .atomic)
  }
  deinit { try? FileManager.default.removeItem(at: url) }
}

struct LXMedia {
  var lyrics: String?
  var file: PlaybackFile?
  var address: URL?

  private static func songKey(_ song: Song) -> String? {
    guard let json = song.meta,
      let info = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? Fields
    else { return nil }
    return
      song.source == "kg"
      ? info.str("songId") + "_" + info.str("hash") : song.source + "_" + info.str("songId")
  }

  private static func cacheLocation(_ text: String, duration: Double, directory: URL) -> (
    URL, Data
  )? {
    let key = Data(("1/0/" + text).utf8)
    let name = Insecure.SHA1.hash(data: key).prefix(8).reversed().map { String(format: "%02x", $0) }
      .joined()
    let cache = directory.deletingLastPathComponent().appending(
      path: "Partitions/win-main/Cache/Cache_Data/" + name + "_s")
    guard let attributes = try? cache.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey]),
      attributes.isSymbolicLink == false, let size = attributes.fileSize, size < 32 * 1024 * 1024,
      Double(size) / 16000 >= duration - 5
    else { return nil }
    return (cache, key)
  }

  private static func audioURL(_ text: String) -> URL? {
    guard let url = Resolution.webURL(text), let host = url.host?.lowercased(),
      host.hasSuffix(".kuwo.cn") || (url.scheme == "https" && host.hasSuffix(".music.126.net")),
      url.port == nil, url.query == nil, url.fragment == nil, url.pathExtension == "mp3"
    else { return nil }
    return url
  }

  // Index just the file attributes. Only the playing track is read and verified.
  static func cachedIDs(_ songs: [Song], directory: URL = LX.directory) async -> Set<String> {
    await Task.detached(priority: .utility) { () -> Set<String> in
      let wanted = songs.filter(\.needsSource)
      guard !wanted.isEmpty else { return [] }
      var db: OpaquePointer?
      defer { sqlite3_close(db) }
      guard
        sqlite3_open_v2(
          directory.appending(path: "lx.data.db").path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK
      else { return [] }
      var stmt: OpaquePointer?
      defer { sqlite3_finalize(stmt) }
      guard
        sqlite3_prepare_v2(
          db, "SELECT url FROM music_url WHERE id=?||'_128k' LIMIT 1", -1, &stmt, nil) == SQLITE_OK
      else { return [] }
      var ids = Set<String>()
      for song in wanted {
        guard let id = songKey(song) else { continue }
        id.withCString { ptr in
          defer {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
          }
          guard sqlite3_bind_text(stmt, 1, ptr, -1, nil) == SQLITE_OK,
            sqlite3_step(stmt) == SQLITE_ROW, sqlite3_column_bytes(stmt, 0) < 16384,
            let value = sqlite3_column_text(stmt, 0)
          else { return }
          let text = String(cString: value)
          if audioURL(text) != nil,
            cacheLocation(text, duration: song.duration, directory: directory) != nil
          {
            ids.insert(song.id)
          }
        }
      }
      return ids
    }.value
  }

  static func lookup(_ song: Song, directory: URL = LX.directory) -> LXMedia {
    var result = LXMedia()
    guard let id = songKey(song) else { return result }
    var db: OpaquePointer?
    defer { sqlite3_close(db) }
    guard
      sqlite3_open_v2(directory.appending(path: "lx.data.db").path, &db, SQLITE_OPEN_READONLY, nil)
        == SQLITE_OK
    else { return result }
    func read(_ sql: String) -> String? {
      var stmt: OpaquePointer?
      defer { sqlite3_finalize(stmt) }
      guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
      return id.withCString { ptr in
        defer { sqlite3_clear_bindings(stmt) }
        guard sqlite3_bind_text(stmt, 1, ptr, -1, nil) == SQLITE_OK,
          sqlite3_step(stmt) == SQLITE_ROW,
          let text = sqlite3_column_text(stmt, 0), sqlite3_column_bytes(stmt, 0) < 512000
        else { return nil }
        return String(cString: text)
      }
    }
    if let encoded = read("SELECT text FROM lyric WHERE id=? AND type='lyric' LIMIT 1"),
      let bytes = Data(base64Encoded: encoded)
    {
      result.lyrics = String(data: bytes, encoding: .utf8)
      if let raw = read("SELECT text FROM lyric WHERE id=? AND type='tlyric' LIMIT 1"),
        let data = Data(base64Encoded: raw), let other = String(data: data, encoding: .utf8)
      {
        result.lyrics?.append("\n" + other)
      }
    }
    guard let text = read("SELECT url FROM music_url WHERE id=?||'_128k' LIMIT 1"),
      let url = audioURL(text)
    else { return result }
    result.address = url
    guard let (cache, key) = cacheLocation(text, duration: song.duration, directory: directory)
    else { return result }
    guard let data = try? Data(contentsOf: cache),
      let audio = extract(data, key: key, duration: song.duration)
    else { return result }
    result.file = try? PlaybackFile(audio)
    return result
  }

  // Chromium Simple Cache sparse ranges can arrive out of order or overlap.
  static func extract(_ data: Data, key: Data, duration: Double) -> Data? {
    let limit = 32 * 1024 * 1024
    var cursor = 24 + key.count
    guard data.count >= cursor + 32, data.count <= limit else { return nil }
    func number(_ offset: Int, _ size: Int = 8) -> UInt64 {
      data[offset..<(offset + size)].reversed().reduce(0) { $0 << 8 | UInt64($1) }
    }
    guard number(0) == 0xfcfb_6d1b_a772_5c30, number(12, 4) == key.count, data[24..<cursor] == key
    else { return nil }
    var ranges = [(Int, Range<Int>)]()
    while cursor < data.count {
      guard data.count - cursor >= 32, ranges.count < 4096, number(cursor) == 0xeb97_bf01_6553_676b,
        number(cursor + 8) < limit, number(cursor + 16) <= data.count - cursor - 32
      else { return nil }
      let offset = Int(number(cursor + 8))
      let length = Int(number(cursor + 16))
      let crc = number(cursor + 24, 4)
      cursor += 32
      guard length > 0, offset + length <= limit else { return nil }
      if crc != 0 {
        let value = data.withUnsafeBytes { ptr in
          crc32(0, ptr.bindMemory(to: Bytef.self).baseAddress! + cursor, uInt(length))
        }
        guard value == crc else { return nil }
      }
      ranges.append((offset, cursor..<(cursor + length)))
      cursor += length
    }
    var audio = Data()
    for (offset, range) in ranges.sorted(by: { $0.0 < $1.0 }) {
      guard offset <= audio.count else { return nil }
      let overlap = audio.count - offset
      if overlap < range.count {
        audio.append(data[(range.lowerBound + overlap)..<range.upperBound])
      }
    }
    guard audio.count > 3,
      audio.starts(with: [0x49, 0x44, 0x33]) || (audio[0] == 0xff && audio[1] & 0xe0 == 0xe0),
      duration <= 0 || Double(audio.count) / 16000 >= duration - 5
    else { return nil }
    return audio
  }
}
