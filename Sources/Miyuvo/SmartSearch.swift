import SwiftUI

struct Recording: Hashable {
  let name, artist, album: String
  init?(_ song: Song) {
    name = Self.key(song.name)
    artist = Self.key(song.artist)
    album = Self.key(song.album)
    guard !name.isEmpty, !artist.isEmpty, !album.isEmpty,
      !["本地音乐", "未知专辑", "未知", "unknown"].contains(album),
      !["未知艺人", "未知歌手", "unknown"].contains(artist),
      song.duration.isFinite, song.duration > 0, !song.live
    else { return nil }
  }
  static func key(_ s: String) -> String {
    s.folding(options: [.widthInsensitive, .caseInsensitive], locale: Locale(identifier: "zh_CN"))
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
  static func same(_ a: Song, _ b: Song) -> Bool {
    guard let key = Recording(a) else { return false }
    return key == Recording(b) && abs(a.duration - b.duration) <= 1
  }
}

struct SearchHits {
  var songs = [Song]()
  var sources = [String: [Song]]()
  var pending = Set(Provider.online)
  var failed = Set<Provider>()
  var raw = [Song]()
  var choices = [String: String]()
  var history = Set<String>()
  var preferredPlatform: Provider?
  static func edition(_ song: Song, query: String) -> Int {
    let context = Recording.key(song.name + " " + song.album)
    let q = Recording.key(query)
    let alternatives = ["翻唱", "cover", "伴奏", "karaoke", "现场", "live", "remix", "纯音乐版", "片段", "试听"]
    if alternatives.contains(where: { context.contains($0) && !q.contains($0) }) { return -14 }
    if context.contains("原唱") || context.contains("studio version") { return 5 }
    return Recording(song) != nil ? 2 : 0
  }
  static func score(_ song: Song, query: String) -> Int {
    let name = Recording.key(song.name)
    let artist = Recording.key(song.artist)
    let q = Recording.key(query)
    if name == q || artist + " " + name == q || name + " " + artist == q { return 100 }
    if name.hasPrefix(q) { return 80 }
    if artist == q { return 85 }
    if name.contains(q) { return 70 }
    if Recording.key(song.album).contains(q) { return 55 }
    if artist.contains(q) { return 45 }
    return 0
  }
  mutating func rebuild(query: String, preferred: Set<String>, preserve: Bool) {
    var ids = Set<String>()
    var buckets = [Recording: [Int]]()
    var groups = [[Song]]()
    let ranked = Dictionary(grouping: raw, by: Provider.platform)
    let ordered = Provider.online.compactMap { ranked[$0] }
    let interleaved = (0..<(ordered.map(\.count).max() ?? 0)).flatMap { i in
      ordered.compactMap { $0.indices.contains(i) ? $0[i] : nil }
    }
    let input = interleaved + (ranked[.library] ?? [])
    for song in input where ids.insert(song.id).inserted {
      if let key = Recording(song) {
        if let i = buckets[key]?.first(where: { i in
          groups[i].allSatisfy { $0.source != song.source && abs($0.duration - song.duration) <= 1 }
        }) {
          groups[i].append(song)
          continue
        }
        buckets[key, default: []].append(groups.count)
      }
      groups.append([song])
    }
    let old = Dictionary(
      uniqueKeysWithValues: songs.enumerated().map { ($0.element.id, $0.offset) })
    var sorted = [(Song, Int, Int)]()
    sources.removeAll()
    for group in groups {
      let previous = group.first { old[$0.id] != nil }
      let picked = group.first { choices[$0.id] == $0.id }
      let song =
        picked ?? (preserve ? previous : nil) ?? group.first {
          Provider.platform(of: $0) == preferredPlatform
        }
        ?? group.first { preferred.contains($0.id) } ?? group.first {
          history.contains($0.id)
        } ?? group[0]
      sources[song.id] = group.sorted {
        (Provider.allCases.firstIndex(of: Provider.platform(of: $0)) ?? Int.max)
          < (Provider.allCases.firstIndex(of: Provider.platform(of: $1)) ?? Int.max)
      }
      let score =
        Self.score(song, query: query) + (preferred.contains(song.id) ? 8 : 0)
        + min(6, (group.count - 1) * 2) + Self.edition(song, query: query)
        + (history.contains(song.id) ? 4 : 0)
      sorted.append((song, preserve ? previous.flatMap { old[$0.id] } ?? Int.max : Int.max, score))
    }
    songs = sorted.sorted { $0.1 == $1.1 ? $0.2 > $1.2 : $0.1 < $1.1 }.map { $0.0 }
  }
}

enum LocalMatch {
  static func simplified(_ text: String) -> String {
    (text.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? text)
      .lowercased()
  }
  static let aliases = [
    "周杰伦": "Jay Chou 周董", "林俊杰": "JJ Lin", "陈奕迅": "Eason Chan", "王菲": "Faye Wong",
    "邓紫棋": "G.E.M. GEM", "五月天": "Mayday", "孙燕姿": "Stefanie Sun", "张学友": "Jacky Cheung",
  ]
  static func expanded(_ term: String) -> String {
    let key = simplified(term).trimmingCharacters(in: .whitespacesAndNewlines)
    return aliases.first {
      $0.value.lowercased().contains(key) && key.count > 1
        && ($0.value.lowercased() == key || $0.value.lowercased().hasPrefix(key + " ")
          || $0.value.lowercased().hasSuffix(" " + key))
    }?.key ?? key
  }
  static func matches(_ song: Song, term: String) -> Bool {
    let text = [song.name, song.artist, song.album].joined(separator: " ")
    if !song.artist.isEmpty,
      let aliases = aliases[song.artist], aliases.localizedCaseInsensitiveContains(term)
    {
      return true
    }
    return matches(text, term: term)
  }
  static func matches(_ text: String, term: String) -> Bool {
    if text.localizedCaseInsensitiveContains(term) { return true }
    if !term.utf8.allSatisfy({ $0 < 128 }) { return simplified(text).contains(simplified(term)) }
    guard
      let pinyin = text.applyingTransform(.mandarinToLatin, reverse: false)?
        .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    else { return false }
    let words = pinyin.split(whereSeparator: \.isWhitespace)
    let query = term.lowercased().replacingOccurrences(of: " ", with: "")
    return words.joined().contains(query) || String(words.compactMap(\.first)).contains(query)
  }
}
