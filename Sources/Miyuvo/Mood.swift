import SwiftUI

extension Mix {
  static func byTime(_ date: Date) -> Mix {
    let hour = Calendar.current.component(.hour, from: date)
    let index =
      (6..<10).contains(hour)
      ? 0
      : (10..<14).contains(hour)
        ? 1 : (14..<18).contains(hour) ? 3 : (18..<22).contains(hour) ? 4 : 5
    return scenes[index]
  }
  var keywords: [String] {
    [genre.lowercased(), name]
      + ([
        "pool": ["morning", "sun", "阳光", "清新", "早安", "pop", "流行"],
        "mist": ["focus", "instrumental", "氛围", "纯音乐", "lo-fi"],
        "piano": ["piano", "钢琴", "古典", "弦乐", "sonata"],
        "jazz": ["soul", "爵士", "blues", "咖啡", "bossa"],
        "sunset": ["rain", "雨", "民谣", "folk", "acoustic", "舒缓"],
        "moon": ["night", "dream", "夜", "月", "梦", "electro"],
        "sleep": ["sleep", "lullaby", "安眠", "摇篮曲", "晚安", "白噪音"],
      ][id] ?? [])
  }
}
extension Library {
  var hasMusic: Bool {
    !data.local.isEmpty || !downloads.records.isEmpty || !data.likes.isEmpty || !data.recent.isEmpty
      || data.lists.contains { !$0.songs.isEmpty }
  }
  func recommend(_ mixes: [SelectionMix]) async -> [SelectionMix: [Song]] {
    let snapshot = data
    let records = downloads.records
    let scene = self.scene
    let offline = AppNetwork.shared.offline
    let task = Task.detached(priority: .userInitiated) {
      var available: Set<String>?
      if offline {
        var ids = Set(records.filter(\.available).map(\.id))
        for row in snapshot.tracks(in: Playlist(name: "", rule: SmartRule())) where row.local {
          if Task.isCancelled { return [SelectionMix: [Song]]() }
          if let file = row.url, file.isFileURL,
            FileManager.default.isReadableFile(atPath: file.path)
          {
            ids.insert(row.id)
          }
        }
        available = ids
      }
      var output = [SelectionMix: [Song]]()
      for mix in mixes where !Task.isCancelled {
        output[mix] = snapshot.selected(
          mix, downloads: records.map(\.song), scene: scene, available: available)
      }
      return output
    }
    return await withTaskCancellationHandler(
      operation: { await task.value }, onCancel: { task.cancel() })
  }
}
struct FrequentPlaylists: View {
  @Environment(Library.self) var lib
  var body: some View {
    let counts = Dictionary(grouping: (lib.data.listens ?? []).compactMap(\.playlistID), by: { $0 })
      .mapValues(\.count)
    let lists = lib.data.lists.filter { counts[$0.id] != nil }.sorted {
      (counts[$0.id] ?? 0) > (counts[$1.id] ?? 0)
    }
    if !lists.isEmpty {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 10) {
          Text("常听歌单").foregroundStyle(.secondary)
          ForEach(lists.prefix(5)) { list in
            Button(list.name + " · " + String(counts[list.id] ?? 0) + " 次") {
              lib.go(.list(list.id))
            }.buttonStyle(ListActionStyle())
          }
        }
      }
    }
  }
}
