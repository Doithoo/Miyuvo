import SwiftUI

@MainActor @Observable final class LibrarySync {
  private struct State: Codable, Equatable {
    var id = UUID()
    var folder: URL?
    var progress = false
    var paired = [UUID: SharedLibrary.Membership]()
  }
  private var state = State()
  private var settings: URL?
  @ObservationIgnored private weak var player: Player?
  @ObservationIgnored private var worker: Task<Void, Never>?
  private(set) var peers = [SharedLibrary]()
  private(set) var busy = false
  var message = ""
  var folder: URL? { state.folder }
  var progress: Bool { state.progress }
  var code: String { String(state.id.uuidString.prefix(8)) }
  func paired(_ peer: SharedLibrary) -> Bool { state.paired[peer.id] != nil }
  func start(_ player: Player) {
    self.player = player
    let file = player.library.root.appending(path: "SyncSettings.json")
    settings = file
    if let raw = try? Data(contentsOf: file),
      let saved = try? JSONDecoder().decode(State.self, from: raw), saved.folder?.isFileURL != false
    {
      state = saved
      schedule()
    }
  }
  private func save(_ next: State) throws {
    guard let settings else { throw Problem("资料库尚未就绪。") }
    try JSONEncoder().encode(next).write(to: settings, options: .atomic)
    state = next
  }
  func connect(_ folder: URL?) {
    var next = State()
    next.id = state.id
    next.folder = folder
    do {
      try save(next)
      peers = []
      message = folder == nil ? "已停止同步，共享文件夹中的文件仍然保留。" : ""
      schedule()
    } catch { message = error.localizedDescription }
  }
  func setProgress(_ value: Bool) {
    var next = state
    next.progress = value
    do {
      try save(next)
      schedule()
    } catch { message = error.localizedDescription }
  }
  func pair(_ peer: SharedLibrary, _ enabled: Bool) {
    var next = state
    next.paired[peer.id] = enabled ? .init() : nil
    do {
      try save(next)
      schedule()
    } catch { message = error.localizedDescription }
  }
  func stop() {
    worker?.cancel()
    worker = nil
    busy = false
  }
  func schedule() {
    stop()
    guard folder != nil else { return }
    worker = Task { [weak self] in
      while !Task.isCancelled {
        guard self?.folder != nil else { return }
        await self?.run()
        try? await Task.sleep(for: .seconds(60))
      }
    }
  }
  private func run() async {
    guard let player, let folder else { return }
    busy = true
    defer { if !Task.isCancelled { busy = false } }
    let lib = player.library
    let position =
      progress
      ? player.current.flatMap(SharedTrack.init).map {
        SharedPosition(track: $0, elapsed: Int(max(0, min(86400, player.progress.elapsed))))
      } : nil
    do {
      let local = await Self.prepare(state.id, lib.data, position)
      try Task.checkCancellation()
      let devices = try await SharedLibrary.exchange(folder, local: local)
      try Task.checkCancellation()
      peers = devices
      var next = state
      var data = lib.data
      var count = 0
      for peer in devices {
        guard let prior = state.paired[peer.id] else { continue }
        let fresh = peer.membership
        guard prior != fresh else { continue }
        count += peer.integrate(&data, since: prior)
        next.paired[peer.id] = fresh
      }
      if count > 0 { try lib.restore(LibraryArchive(collection: data), replace: true) }
      if next != state { try save(next) }
      message =
        Date().formatted(date: .omitted, time: .standard)
        + (count > 0 ? " · 新增 \(count) 条收藏，已创建恢复快照。" : " · 同步完成")
    } catch {
      if !Task.isCancelled { message = "同步未完成，请检查文件夹和权限。" + error.localizedDescription }
    }
  }
  nonisolated private static func prepare(
    _ id: UUID, _ data: CollectionData, _ position: SharedPosition?
  ) async -> SharedLibrary {
    SharedLibrary(id: id, data: data, position: position)
  }
}

struct SyncSettings: View {
  @Environment(Player.self) var player
  @State private var pending: URL?
  var body: some View {
    let sync = player.sync
    Form {
      Section("通过共享文件夹同步") {
        if let folder = sync.folder {
          LabeledContent("本机识别码", value: sync.code)
          Text(folder.path).lineLimit(1).truncationMode(.middle).hoverHint(folder.path)
          Toggle("共享当前在线歌曲和进度", isOn: Binding(get: { sync.progress }, set: sync.setProgress))
          HStack {
            Button(sync.busy ? "正在同步…" : "立即同步") { sync.schedule() }.disabled(sync.busy)
            Button("在 Finder 中显示") { NSWorkspace.shared.open(folder) }
            Spacer()
            Button("停止同步") { sync.connect(nil) }
          }.setting(.shared)
        } else {
          Button("选择共享文件夹…") {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            if panel.runModal() == .OK { pending = panel.url }
          }.setting(.shared)
        }
        if !sync.message.isEmpty {
          Text(sync.message).textSelection(.enabled).foregroundStyle(.secondary)
        }
        Text("在两台 Mac 上选择同一个受信任的专用文件夹，例如 iCloud 云盘中的文件夹。运行时每分钟检查一次。仅同步普通歌单与喜欢中的在线歌曲。").font(
          .callout
        ).foregroundStyle(.secondary)
      }
      Section("配对设备") {
        if sync.peers.isEmpty { Text("暂无其他设备").foregroundStyle(.secondary) }
        ForEach(sync.peers) { peer in
          let paired = sync.paired(peer)
          HStack {
            VStack(alignment: .leading) {
              Text(peer.label).font(.headline)
              Text("\(peer.lists.count) 个歌单 · \(peer.likes.count) 首喜欢").foregroundStyle(.secondary)
            }
            Spacer()
            Button(paired ? "解除配对" : "配对并合并") { sync.pair(peer, !paired) }
          }
          if paired, let p = peer.position {
            Button("从 " + clock(Double(p.elapsed)) + " 续听「" + p.track.name + "」") {
              player.resumeShared(p)
            }
          }
        }
        Text("请在两端核对识别码并分别配对。仅合并新增收藏，保留本机名称、顺序和版本。删除操作互不影响。合并前自动备份。").font(.callout)
          .foregroundStyle(.secondary).setting(.pair)
      }
    }.alert(
      "开始共享在线收藏？", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
      presenting: pending
    ) { url in
      Button("取消", role: .cancel) {}
      Button("开始共享") { sync.connect(url) }
    } message: { url in
      Text("共享目录中的 JSON 明文保存歌单名、在线曲目信息与喜欢。所有能访问目录的人均可读写。配对控制本机合并，停止同步后需自行清理共享副本。\n" + url.path)
    }
  }
}
