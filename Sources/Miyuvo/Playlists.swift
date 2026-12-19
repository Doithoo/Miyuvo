import SwiftUI

struct SmartRule: Codable, Equatable {
  enum Pool: String, Codable, CaseIterable {
    case all = "整个资料库"
    case liked = "我喜欢"
    case recent = "最近播放"
    case local = "本地音乐"
    case downloads = "已下载"
  }
  var pool = Pool.all
  var artist = ""
  var album = ""
  var keyword = ""
  var minimum = 0
  func matches(_ song: Song) -> Bool {
    func matches(_ text: String, _ query: String) -> Bool {
      let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
      return query.isEmpty || text.localizedCaseInsensitiveContains(query)
    }
    return matches(song.name, keyword) && matches(song.artist, artist) && matches(song.album, album)
      && song.duration >= Double(minimum) * 60
  }
}
extension CollectionData {
  func tracks(in list: Playlist, downloads: [Song] = []) -> [Song] {
    guard let rule = list.rule else { return list.songs }
    let input: [Song]
    switch rule.pool {
    case .liked: input = likes
    case .recent: input = recent
    case .local: input = local
    case .downloads: input = downloads
    case .all:
      input = downloads + local + likes + lists.filter { $0.rule == nil }.flatMap(\.songs) + recent
    }
    var seen = Set<String>()
    return input.filter { rule.matches($0) && seen.insert($0.id).inserted }
  }
  mutating func collect(_ songs: [Song], into id: String?) {
    var target: [Song]
    if let id {
      guard let list = lists.first(where: { $0.id == id && $0.rule == nil }) else { return }
      target = list.songs
    } else {
      target = likes
    }
    var ids = Set(target.map(\.id))
    let unique = songs.filter { ids.insert($0.id).inserted }
    if let i = lists.firstIndex(where: { $0.id == id }) {
      if UserDefaults.standard.bool(forKey: "addToStart") {
        lists[i].songs.insert(contentsOf: unique, at: 0)
      } else {
        lists[i].songs += unique
      }
    } else if id == nil {
      likes = unique + likes
    }
  }
  mutating func move(_ ids: Set<String>, in id: String, to destination: String, after: Bool) {
    guard let i = lists.firstIndex(where: { $0.id == id && $0.rule == nil }),
      !ids.contains(destination)
    else { return }
    let songs = lists[i].songs
    let moving = songs.filter { ids.contains($0.id) }
    var rest = songs.filter { !ids.contains($0.id) }
    guard !moving.isEmpty, let target = rest.firstIndex(where: { $0.id == destination }) else {
      return
    }
    rest.insert(contentsOf: moving, at: target + (after ? 1 : 0))
    lists[i].songs = rest
  }
}

struct RuleEditor: View {
  @Environment(Library.self) var lib
  @Environment(\.dismiss) var dismiss
  @State var draft: Playlist
  @State var rule: SmartRule
  init(list: Playlist) {
    _draft = State(initialValue: list)
    _rule = State(initialValue: list.rule ?? SmartRule())
  }
  var body: some View {
    let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
    var preview = draft
    preview.rule = rule
    return VStack(alignment: .leading, spacing: 15) {
      Label("智能歌单", systemImage: "sparkles").font(.title2.bold())
      Form {
        TextField("歌单名称", text: $draft.name)
        Picker("从这里选歌", selection: $rule.pool) {
          ForEach(SmartRule.Pool.allCases, id: \.self) { Text($0.rawValue) }
        }
        TextField("歌名包含", text: $rule.keyword, prompt: Text("不限"))
        TextField("艺人包含", text: $rule.artist, prompt: Text("不限"))
        TextField("专辑包含", text: $rule.album, prompt: Text("不限"))
        Stepper(
          rule.minimum == 0 ? "时长不限" : "至少 \(rule.minimum) 分钟", value: $rule.minimum, in: 0...60)
      }.textFieldStyle(.roundedBorder)
      Text(
        "同时满足以上条件 · 匹配 \(lib.data.tracks(in:preview,downloads:lib.downloads.saved).count) 首，随资料库自动更新"
      ).foregroundStyle(
        .secondary)
      HStack {
        Spacer()
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("保存") {
          draft.name = name
          draft.rule = rule
          if let i = lib.data.lists.firstIndex(where: { $0.id == draft.id }) {
            lib.data.lists[i] = draft
          } else {
            lib.data.lists.append(draft)
          }
          lib.go(.list(draft.id))
          dismiss()
        }.disabled(name.isEmpty).keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 420)
  }
}

struct BatchBar: View {
  @Environment(Library.self) var lib
  @Environment(Player.self) var player
  let list: Playlist
  let tracks: [Song]
  @Binding var ids: Set<String>
  let done: () -> Void
  @State private var remove = false
  var body: some View {
    let selected = tracks.filter { ids.contains($0.id) }
    return HStack {
      Button(!tracks.isEmpty && selected.count == tracks.count ? "取消全选" : "全选") {
        ids = selected.count == tracks.count ? [] : Set(tracks.map(\.id))
      }.keyboardShortcut("a").hoverHint("选择或取消选择所有页的 \(tracks.count) 首歌曲")
      Text("已选 \(selected.count) 首").foregroundStyle(.secondary)
      Spacer()
      Group {
        Button("下载…") { lib.downloads.ask(selected, group: list.name) }
        Button("加入队尾") {
          player.append(selected)
          ids = []
        }
        Button("喜欢") {
          lib.data.collect(selected, into: nil)
          ids = []
        }
        Menu("添加到歌单") {
          Button("新建歌单…") { lib.beginPlaylist(selected) }
          ForEach(lib.data.lists.filter { $0.id != list.id && $0.rule == nil }) { target in
            Button(target.name) {
              lib.data.collect(selected, into: target.id)
              ids = []
            }
          }
        }.fixedSize()
        if list.rule == nil {
          Button("移除…", role: .destructive) { remove = true }.alert(
            "从歌单中移除 \(selected.count) 首歌？", isPresented: $remove
          ) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) {
              if let i = lib.data.lists.firstIndex(where: { $0.id == list.id }) {
                let removing = Set(selected.map(\.id))
                lib.data.lists[i].songs.removeAll { removing.contains($0.id) }
              }
              ids = []
            }
          } message: {
            Text("保留原始文件与其他歌单中的歌曲。")
          }
        }
      }.disabled(selected.isEmpty)
      Button("完成", action: done).keyboardShortcut(.cancelAction)
    }.tint(.primary).lineLimit(1).padding(.bottom, 10)
  }
}
