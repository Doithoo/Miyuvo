import SwiftUI
import UniformTypeIdentifiers

struct LibraryArchive: Codable {
  var format = 1
  var created = Date()
  var collection: CollectionData
  var playlistOnly: Bool? = false
  var summary: String {
    "\(collection.lists.count) 个歌单，\(collection.likes.count) 首喜欢，\(collection.local.count) 个本地引用"
  }
  static func read(_ file: URL) throws -> Self {
    guard file.isFileURL,
      (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) < 128 * 1024 * 1024
    else { throw Problem("备份过大或无法读取。") }
    let archive = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
    let data = archive.collection
    guard archive.format == 1, Set(data.lists.map(\.id)).count == data.lists.count else {
      throw Problem("备份版本不受支持或歌单重复。")
    }
    for group in [
      data.moments?.map(\.song) ?? [], data.listens?.map(\.song) ?? [], data.likes, data.recent,
      data.local, [data.last].compactMap { $0 },
    ]
      + data.lists.map(\.songs)
    {
      for song in group {
        guard !song.id.isEmpty, song.duration >= 0, song.duration.isFinite,
          song.url.map({ song.local ? $0.isFileURL : Resolution.webURL($0.absoluteString) != nil })
            ?? true
        else { throw Problem("备份中含有无效的歌曲。") }
      }
    }
    return archive
  }
  func write(_ url: URL) throws {
    try JSONEncoder().encode(self).write(to: url, options: .atomic)
  }
  func preview(_ data: CollectionData) -> String {
    var common = 0
    var conflicts = 0
    for list in collection.lists {
      guard let other = data.lists.first(where: { $0.id == list.id }) else { continue }
      common += 1
      if other != list { conflicts += 1 }
    }
    let liked = Set(data.likes.map(\.id))
    let newLikes = Set(collection.likes.map(\.id)).subtracting(liked).count
    return
      "歌单新增 \(collection.lists.count-common) 个，相同 \(common-conflicts) 个，冲突 \(conflicts) 个。新增喜欢 \(newLikes) 首。"
  }
  func merging(into data: CollectionData) -> CollectionData {
    var result = data
    for list in collection.lists {
      if let i = result.lists.firstIndex(where: { $0.id == list.id }) {
        if result.lists[i].rule == nil && list.rule == nil {
          var ids = Set(result.lists[i].songs.map(\.id))
          result.lists[i].songs += list.songs.filter { ids.insert($0.id).inserted }
        }
      } else {
        result.lists.append(list)
      }
    }
    if let skipped = collection.skipped {
      result.skipped = (result.skipped ?? [:]).merging(skipped, uniquingKeysWith: max)
    }
    if let counts = collection.playCounts, !counts.isEmpty {
      var combined = result.playCounts ?? [:]
      combined.merge(counts, uniquingKeysWith: max)
      result.playCounts = combined
    }
    if let aliases = collection.aliases {
      result.aliases = (result.aliases ?? [:]).merging(aliases, uniquingKeysWith: { a, _ in a })
    }
    if let moments = collection.moments {
      var ids = Set(result.moments?.map(\.id) ?? [])
      result.moments = (result.moments ?? []) + moments.filter { ids.insert($0.id).inserted }
    }
    if let listens = collection.listens {
      var ids = Set(result.listens?.map(\.id) ?? [])
      let events = (result.listens ?? []) + listens.filter { ids.insert($0.id).inserted }
      result.listens = Array(events.sorted { $0.date < $1.date }.suffix(10000))
    }
    result.collect(collection.likes, into: nil)
    var ids = Set(result.local.map(\.id))
    result.local += collection.local.filter { ids.insert($0.id).inserted }
    return result
  }
  @MainActor func export(_ name: String) throws -> Bool {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = name + ".json"
    guard panel.runModal() == .OK, let file = panel.url else { return false }
    try write(file)
    return true
  }
}

struct LibraryTools: View {
  @Environment(\.openWindow) private var openWindow
  private func show(_ page: Page) {
    library.go(page)
    openWindow(id: "main")
  }
  @Environment(Library.self) private var library
  @State private var pending: LibraryArchive?
  @State private var status = ""
  @AppStorage("rememberScroll") private var rememberScroll = true
  @AppStorage("addToStart") private var addToStart = false
  var body: some View {
    Form {
      Section("歌单") {
        Toggle("记住歌单位置、排序和筛选条件", isOn: $rememberScroll).setting(.scroll)
        Toggle("新添加的歌曲放在歌单顶部", isOn: $addToStart).setting(.adding)
      }
      Section("资料库管理") {
        HStack {
          Button("查找重复歌曲") { show(.duplicates) }.setting(.duplicates)
          Button("检查丢失文件") { show(.missing) }.setting(.missing)
        }
      }
      Section("备份与恢复") {
        HStack {
          Button("导出资料库…") {
            do {
              if try LibraryArchive(collection: library.data).export("Miyuvo 资料库") {
                status = "备份已导出。"
              }
            } catch { status = error.localizedDescription }
          }
          Button("从备份恢复…") {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            if panel.runModal() == .OK, let file = panel.url {
              do { pending = try LibraryArchive.read(file) } catch {
                status = "无法读取备份。" + error.localizedDescription
              }
            }
          }
          Button("查看自动备份") {
            do {
              try FileManager.default.createDirectory(
                at: library.snapshots, withIntermediateDirectories: true)
              NSWorkspace.shared.open(library.snapshots)
            } catch { status = error.localizedDescription }
          }
        }.setting(.backup)
        Text("备份包含歌单、喜欢、最近播放、播放次数和本地文件路径。音频、下载索引和音源脚本留在原处。右键侧栏歌单可单独导出。").font(.callout)
          .foregroundStyle(
            .secondary)
        if !status.isEmpty { Text(status).textSelection(.enabled) }
      }
    }
    .alert(
      "检查备份内容", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
      presenting: pending
    ) { archive in
      Button("取消", role: .cancel) {}
      Button("合并") { restore(archive, false) }
      Button("替换资料库", role: .destructive) { restore(archive, true) }
        .disabled(
          archive.playlistOnly == true)
    } message: { archive in
      Text(
        "\(archive.created.formatted())\n\(archive.summary)。\n\(archive.preview(library.data))\n合并为普通歌单补充新曲目，保留本机名称、版本、规则和历史，播放次数取较大值。替换会覆盖资料库。操作前自动创建快照。"
      )
    }
  }
  private func restore(_ archive: LibraryArchive, _ replace: Bool) {
    do {
      try library.restore(archive, replace: replace)
      status = "已恢复。" + LibraryArchive(collection: library.data).summary
    } catch { status = "恢复失败。" + error.localizedDescription }
  }
}

struct ListPosition: Codable {
  var id: String?
  var filter: String
  var scope: TrackFilter
  var order: TrackOrder
  var pageIndex: Int
}
