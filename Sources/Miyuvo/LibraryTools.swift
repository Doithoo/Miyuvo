import SwiftUI
import UniformTypeIdentifiers

struct LibraryArchive: Codable {
  var format = 1
  var created = Date()
  var collection: CollectionData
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
    for group in [data.likes, data.recent, data.local, [data.last].compactMap { $0 }]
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
  func merging(into data: CollectionData) -> CollectionData {
    var result = data
    result.merge(collection.lists)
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
  @Environment(Library.self) private var library
  @State private var pending: LibraryArchive?
  @State private var status = ""
  @AppStorage("rememberScroll") private var rememberScroll = true
  @AppStorage("addToStart") private var addToStart = false
  var body: some View {
    Form {
      Section("歌单") {
        Toggle("记住歌单位置和筛选词", isOn: $rememberScroll)
        Toggle("新添加的歌曲放在歌单顶部", isOn: $addToStart)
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
        }
        Text("备份包含歌单、喜欢、最近播放和本地文件路径。音频、下载索引和音源脚本留在原处。右键侧栏歌单可单独导出。").font(.callout).foregroundStyle(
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
          archive.collection.lists.count == 1 && archive.collection.likes.isEmpty
            && archive.collection.local.isEmpty && archive.collection.recent.isEmpty)
    } message: { archive in
      let existing = Set(library.data.lists.map(\.id))
      let common = archive.collection.lists.filter { existing.contains($0.id) }.count
      Text(
        "\(archive.created.formatted())\n\(archive.summary)。其中 \(common) 个歌单与本机重合。\n合并会补充新曲目并保留本机历史。替换会覆盖现有资料库。两种方式都会先创建本地快照。"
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

struct ListPosition {
  var id: String?
  var filter: String
  var cached: Bool
}
