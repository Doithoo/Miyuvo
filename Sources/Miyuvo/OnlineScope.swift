import SwiftUI

struct SearchEntity: Identifiable, Hashable {
  let scope: LocalScope
  let key, title, art, subtitle: String
  var id: String { scope.rawValue + key }
  var shelf: Shelf {
    Shelf(source: .wy, key: key, title: title, subtitle: subtitle, art: art, chart: false)
  }
  func songs() async throws -> [Song] {
    guard Int64(key) != nil else { throw Problem("无效的曲库编号。") }
    let artist = scope == .artist
    let data = try await Catalog.request(
      "https://music.163.com/api/" + (artist ? "artist/" : "album/") + key)
    let obj = try JSONSerialization.jsonObject(with: data) as? Fields
    let album = obj?["album"] as? Fields
    let rows = (artist ? obj?["hotSongs"] : (album?["songs"] ?? obj?["songs"])) as? [Fields] ?? []
    let tracks = Catalog.neteaseSongs(rows)
    guard !tracks.isEmpty else { throw Problem("暂时无法读取作品，请稍后重试。") }
    return tracks
  }
}
struct OnlineScope {
  var entities = [SearchEntity]()
  var songs = [Song]()
  static func search(_ term: String, _ scope: LocalScope) async throws -> Self {
    let kind: [LocalScope: String] = [.artist: "100", .album: "10", .list: "1000", .words: "1006"]
    guard let type = kind[scope] else { return Self() }
    let data = try await Catalog.request(
      "https://music.163.com/api/search/get/web",
      ["s": term, "type": type, "limit": "40", "offset": "0"])
    return try parse(data, scope)
  }
  static func parse(_ data: Data, _ scope: LocalScope) throws -> Self {
    let obj = try JSONSerialization.jsonObject(with: data) as? Fields
    guard let result = obj?["result"] as? Fields else { throw Problem("该搜索范围暂不可用。") }
    if scope == .words {
      return Self(songs: Catalog.neteaseSongs(result["songs"] as? [Fields] ?? []))
    }
    let key = scope == .artist ? "artists" : scope == .album ? "albums" : "playlists"
    var seen = Set<String>()
    let entities = (result[key] as? [Fields] ?? []).compactMap { row -> SearchEntity? in
      let id = row.str("id")
      let title = row.str("name")
      guard !title.isEmpty, Int64(id) != nil, seen.insert(id).inserted else { return nil }
      let byline =
        (row["artist"] as? Fields)?.str("name") ?? (row["creator"] as? Fields)?.str("nickname")
        ?? "热门作品"
      let art = row.str("picUrl").isEmpty ? row.str("coverImgUrl") : row.str("picUrl")
      return SearchEntity(
        scope: scope, key: id, title: title,
        art: art.replacingOccurrences(of: "http://", with: "https://"), subtitle: byline)
    }
    return Self(entities: entities)
  }
}
struct EntityGrid: View {
  var items: [SearchEntity]
  var choose: (SearchEntity) -> Void
  var body: some View {
    LazyVGrid(
      columns: [GridItem(.adaptive(minimum: 138, maximum: 214), spacing: 20)], alignment: .leading,
      spacing: 22
    ) {
      ForEach(items) { item in
        Button {
          choose(item)
        } label: {
          CaptionedCover(art: item.art, title: item.title, subtitle: item.subtitle)
        }.buttonStyle(ArtworkButton()).hoverHint(item.title + " · " + item.subtitle)
      }
    }
  }
}
