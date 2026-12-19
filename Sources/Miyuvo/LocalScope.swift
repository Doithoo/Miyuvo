import Foundation

enum LocalScope: String, CaseIterable {
  case all = "全部"
  case song = "歌曲"
  case artist = "艺人"
  case album = "专辑"
  case list = "歌单"
  case words = "歌词"
  func results(_ term: String, collection: CollectionData, downloads: [Song], files: [URL])
    -> [Song]
  {
    var seen = Set<String>()
    if self == .list {
      return collection.lists.filter { LocalMatch.matches($0.name, term: term) }
        .flatMap { collection.tracks(in: $0, downloads: downloads) }.filter {
          seen.insert($0.id).inserted
        }
    }
    let local = Dictionary(zip(downloads.map(\.id), files), uniquingKeysWith: { a, _ in a })
    let input = collection.tracks(in: Playlist(name: "", rule: SmartRule()), downloads: downloads)
    var rows = [Song]()
    let favorites = Set(
      (collection.moments ?? []).filter { LocalMatch.matches($0.text ?? "", term: term) }
        .map { $0.song.id })
    for song in input + (collection.moments ?? []).map(\.song) where seen.insert(song.id).inserted {
      if Task.isCancelled { return [] }
      var copy = song
      if self == .all || self == .song, let alias = collection.aliases?[song.id],
        LocalMatch.matches(alias, term: term)
      {
        rows.append(song)
        continue
      }
      switch self {
      case .artist:
        copy.name = ""
        copy.album = ""
      case .album:
        copy.name = ""
        copy.artist = ""
      case .song:
        copy.artist = ""
        copy.album = ""
      case .words:
        if favorites.contains(song.id) {
          rows.append(song)
          continue
        }
        guard let url = song.local ? song.url : local[song.id], url.isFileURL else { continue }
        let path = url.deletingPathExtension().appendingPathExtension("lrc")
        if let size = try? path.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 2_000_000,
          let text = try? String(contentsOf: path, encoding: .utf8),
          text.split(whereSeparator: \.isNewline).contains(where: {
            LocalMatch.matches(String($0), term: term)
          })
        {
          rows.append(song)
        }
        continue
      default: break
      }
      if LocalMatch.matches(copy, term: term) { rows.append(song) }
    }
    return rows
  }
}
