import SwiftUI

extension Downloads {
  func openFolder() {
    do {
      try FileManager.default.createDirectory(at: options.folder, withIntermediateDirectories: true)
      NSWorkspace.shared.open(options.folder)
    } catch { library?.notice = "无法打开下载目录，请在设置中更改。" }
  }
}
struct DownloadSettings: View {
  @State private var coverSize = "计算中…"
  @Bindable var store: Downloads
  var body: some View {
    Form {
      Section("保存位置") {
        HStack {
          Label(store.options.folder.path(percentEncoded: false), systemImage: "folder").lineLimit(
            1
          ).truncationMode(.middle).hoverHint(store.options.folder.path)
          Spacer()
          Button("更改…") {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            if panel.runModal() == .OK, let folder = panel.url { store.options.folder = folder }
          }
        }.setting(.folder)
        Toggle("按歌单名称创建子文件夹", isOn: $store.options.grouped).setting(.grouped)
        Picker("文件命名", selection: $store.options.naming) {
          Text("歌曲名 - 艺人").tag(0)
          Text("艺人 - 歌曲名").tag(1)
          Text("歌曲名").tag(2)
        }.setting(.naming)
      }
      Section("下载任务") {
        Picker("同时下载", selection: $store.options.limit) {
          ForEach(1...4, id: \.self) { Text("\($0) 首").tag($0) }
        }.setting(.limit)
        Picker("自定义音源音质", selection: $store.options.quality) {
          Text("跟随播放设置").tag("")
          ForEach(QualityLabel.choices, id: \.self) { Text(QualityLabel.display($0)).tag($0) }
        }.setting(.downloadQuality)
        Text("下载失败时按「播放」中勾选的顺序尝试备用音源，仅请求原平台的曲目。")
          .font(.callout).foregroundStyle(.secondary)
        Toggle("一并保存同步歌词（LRC）", isOn: $store.options.lyrics).setting(.lrc)
        Toggle("一并保存封面（JPG）", isOn: $store.options.artwork).setting(.art)
      }
      Section("储存空间") {
        LabeledContent("封面缓存", value: coverSize).task {
          coverSize = await Task.detached {
            let files =
              (try? FileManager.default.contentsOfDirectory(
                at: LocalFiles.covers, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            return ByteCountFormatter.string(
              fromByteCount: files.reduce(0) {
                $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
              }, countStyle: .file)
          }.value
        }.setting(.storage)
        LabeledContent("音频 · \(store.records.filter(\.available).count) 首", value: store.size)
          .setting(.audio)
        LabeledContent(
          "歌词与附带封面",
          value: ByteCountFormatter.string(fromByteCount: store.diskUsage.extras, countStyle: .file)
        ).setting(.extras)
        LabeledContent(
          "网络响应缓存",
          value: ByteCountFormatter.string(
            fromByteCount: Int64(
              AppNetwork.shared.session.configuration.urlCache?.currentDiskUsage ?? 0),
            countStyle: .file)
        ).setting(.cache)
        LabeledContent("下载目录可用空间", value: store.availableSpace).setting(.capacity)
        Text("仅保存可获取的歌词与封面。同名文件自动编号，更改目录不会移动已有文件。可在「已下载」中管理文件。").font(.callout).foregroundStyle(
          .secondary)
      }
    }
  }
}

struct DownloadQueueView: View {
  let store: Downloads
  @State private var expanded = false

  private func retryHint(_ job: Downloads.Job) -> String {
    let action = job.paused ? "继续下载" : "重试下载"
    guard job.song.needsSource, job.song.source != "audius", let library = store.library,
      let primary = library.active, !library.fallbackSources(after: primary).isEmpty
    else { return action }
    return action + "，主音源失败时自动尝试已勾选的备用音源"
  }

  var body: some View {
    if let issue = store.issue { Text(issue).foregroundStyle(.red) }
    if !store.jobs.isEmpty {
      VStack(spacing: 10) {
        HStack {
          Text("待完成 " + String(store.jobs.count) + " 首").font(.headline)
          Spacer()
          Button("全部暂停") { store.pauseAll() }
          Button("继续全部") { store.resumeAll() }.disabled(AppNetwork.shared.offline)
        }
        ForEach(store.batches) { batch in
          Text(batch.label).font(.callout).foregroundStyle(.secondary).monospacedDigit().frame(
            maxWidth: .infinity, alignment: .leading)
        }
        ForEach(Array(store.jobs.prefix(expanded ? store.jobs.count : 3))) { job in
          HStack(spacing: 12) {
            Cover(job.song.art, 7, seed: job.song.coverSeed).frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 5) {
              HStack {
                Text(job.song.name).lineLimit(1).fontWeight(.medium).layoutPriority(1)
                Spacer()
                if let label = store.backupLabels[job.id] {
                  Text("备用音源 · \(label)").font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).hoverHint(label)
                }
                if let value = job.progress, job.error == nil {
                  Text(value, format: .percent).monospacedDigit()
                }
              }
              if job.paused {
                Text("已暂停 · 支持续传时从断点继续").font(.caption).foregroundStyle(.secondary)
              } else if let message = job.error {
                Text(message).foregroundStyle(.secondary).font(.caption).lineLimit(2).hoverHint(
                  message)
              } else {
                ProgressView(value: job.progress).progressViewStyle(.linear).controlSize(.small)
              }
            }
            if job.paused || job.error != nil {
              Button(job.paused ? "继续" : "重试") { store.retry(job.id) }.disabled(
                AppNetwork.shared.offline
              )
              .hoverHint(retryHint(job))
            } else {
              Button("暂停") { store.pause(job.id) }
            }
            Glyph("xmark", job.error == nil ? "取消下载" : "移除任务", 11) { store.cancel(job.id) }
          }
        }
        if store.jobs.count > 3 {
          Button(expanded ? "收起任务" : "查看全部 \(store.jobs.count) 项任务") { expanded.toggle() }
            .buttonStyle(.plain)
        }
      }.padding(14).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
        .padding(.bottom, 18)
    }
  }
}

enum TrackDownloadState: Equatable {
  case idle, pending, paused, failed, missing
  case saved(URL)

  init(job: Downloads.Job?, record: OfflineTrack?) {
    if let job {
      self = job.paused ? .paused : job.error == nil ? .pending : .failed
    } else if let record {
      self = record.available ? .saved(record.file) : .missing
    } else {
      self = .idle
    }
  }

  var status: String {
    switch self {
    case .idle: "未下载"
    case .pending: "下载中"
    case .paused: "下载已暂停"
    case .failed: "下载失败"
    case .missing: "下载文件不可用"
    case .saved: "已下载，可离线播放"
    }
  }

  var actionLabel: String {
    switch self {
    case .idle: "下载当前歌曲"
    case .pending, .paused, .failed: status + "，查看任务"
    case .missing: status + "，重新下载当前歌曲"
    case .saved: "已下载，在 Finder 中显示"
    }
  }
}

extension Downloads {
  func displayState(for id: String) -> TrackDownloadState {
    TrackDownloadState(job: jobs.first { $0.id == id }, record: record(id))
  }
}

private struct TrackDownloadIcon: View {
  @Environment(\.activeAccent) private var accent
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast
  let state: TrackDownloadState
  let size: CGFloat

  private var teal: Color {
    if contrast == .increased {
      return scheme == .dark
        ? Color(red: 0.5, green: 0.95, blue: 0.82) : Color(red: 0, green: 0.36, blue: 0.32)
    }
    return scheme == .dark
      ? Color(red: 0.34, green: 0.81, blue: 0.72) : Color(red: 0.06, green: 0.5, blue: 0.43)
  }

  var body: some View {
    switch state {
    case .saved, .paused, .pending:
      // Keep download states distinct from playback and row selection at list size.
      let color = state == .paused ? Color.secondary : state == .pending ? accent : teal
      Path { path in
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
          CGPoint(x: size * x / 16, y: size * y / 16)
        }
        if state == .paused {
          for x: CGFloat in [6, 10] {
            path.move(to: point(x, 2.5))
            path.addLine(to: point(x, 8.5))
          }
        } else if state == .pending {
          path.move(to: point(8, 1))
          path.addLine(to: point(8, 9))
          path.move(to: point(4.5, 5.5))
          path.addLine(to: point(8, 9))
          path.addLine(to: point(11.5, 5.5))
        } else {
          path.move(to: point(4, 6))
          path.addLine(to: point(7, 9))
          path.addLine(to: point(12.5, 2.5))
        }
        path.move(to: point(1, 9))
        path.addLine(to: point(1, 11.5))
        path.addQuadCurve(to: point(3.5, 14), control: point(1, 14))
        path.addLine(to: point(12.5, 14))
        path.addQuadCurve(to: point(15, 11.5), control: point(15, 14))
        path.addLine(to: point(15, 9))
      }
      .stroke(color, style: StrokeStyle(lineWidth: size * 0.115, lineCap: .round, lineJoin: .round))
      .frame(width: size, height: size)
    case .idle:
      Image(systemName: "arrow.down").foregroundStyle(Color(nsColor: .secondaryLabelColor))
    case .failed, .missing:
      Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
    }
  }
}

struct TrackDownloadBadge: View {
  let store: Downloads
  let song: Song

  var body: some View {
    let state = store.displayState(for: song.id)
    if state != .idle {
      TrackDownloadIcon(state: state, size: 13)
        .font(.system(size: 12, weight: .medium)).fixedSize()
        .accessibilityLabel(Text(state.status)).hoverHint(state.status)
    }
  }
}

struct TrackDownloadButton: View {
  @Environment(Library.self) var lib
  let song: Song
  var size: CGFloat = 14

  var body: some View {
    let store = lib.downloads
    let state = store.displayState(for: song.id)
    Glyph(icon: TrackDownloadIcon(state: state, size: size), state.actionLabel, size) {
      switch state {
      case .pending, .paused, .failed:
        lib.go(.downloads)
      case .saved(let file):
        NSWorkspace.shared.activateFileViewerSelecting([file])
      case .idle, .missing:
        store.ask([song])
      }
    }.disabled(AppNetwork.shared.offline && (state == .idle || state == .missing))
  }
}

struct DownloadActions: View {
  let store: Downloads
  let song: Song
  let group: String?
  @Environment(Library.self) private var lib
  var body: some View {
    if store.jobs.contains(where: { $0.id == song.id }) {
      Button("查看下载任务") { lib.go(.downloads) }
      Button("取消下载任务") { store.cancel(song.id) }
    } else if let item = store.record(song.id), item.available {
      Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.file]) }
      if ["mp3", "m4a"].contains(item.file.pathExtension.lowercased()) {
        Menu("管理下载") {
          Button("另存带歌曲标签的副本…") { TaggedAudio.save(item, library: lib) }
          Divider()
          Button("移除下载…") { store.removing = item }
        }
      } else {
        Button("移除下载…") { store.removing = item }
      }
    } else {
      Button(store.record(song.id) == nil ? "下载到本机…" : "重新下载…") {
        store.ask([song], group: group)
      }.disabled(AppNetwork.shared.offline)
      if let item = store.record(song.id) {
        Button("重新定位文件…") { store.locate(item) }
        Button("移除失效记录") { try? store.remove(item, trash: false) }
      }
    }
  }
}

struct DownloadConfirmation: ViewModifier {
  @Bindable var downloads: Downloads
  @Environment(Library.self) private var lib
  func body(content: Self.Content) -> some View {
    content.alert(
      downloads.duplicates.isEmpty
        ? "下载 \(downloads.pending.count) 首歌曲？" : "本机已有 \(downloads.duplicates.count) 首相同录音",
      isPresented: Binding(
        get: { !downloads.pending.isEmpty || !downloads.duplicates.isEmpty },
        set: {
          if !$0 {
            downloads.pending = []
            downloads.duplicates = []
          }
        }),
      presenting: (downloads.pending, downloads.duplicates)
    ) { selection in
      let (songs, duplicates) = selection
      Button("取消", role: .cancel) {}
      if (songs + duplicates).contains(where: { $0.needsSource && $0.source != "audius" })
        && lib.active == nil
      {
        Button("配置播放音源…") {
          lib.guide.open(.setup, requested: (songs + duplicates).first(where: \.needsSource))
        }
      } else {
        if !songs.isEmpty { Button("下载 \(songs.count) 首新录音") { downloads.enqueue(songs) } }
        if !duplicates.isEmpty {
          Button("仍下载全部 \(songs.count + duplicates.count) 首") {
            downloads.enqueue(songs + duplicates)
          }
        }
      }
    } message: { selection in
      let custom = (selection.0 + selection.1).contains { $0.needsSource && $0.source != "audius" }
      let backups = lib.active.map { lib.fallbackSources(after: $0).count } ?? 0
      let notice =
        lib.active == nil
        ? "这些歌曲需要兼容的音源。请先配置音源，再重新选择下载。"
        : backups == 0
        ? "自定义音源会收到曲目信息。"
        : "主音源失败时会依次尝试已勾选的 \(backups) 个备用音源。使用的音源会收到曲目信息。"
      Text(
        (downloads.duplicates.isEmpty ? downloads.estimate : "重复录音会另存副本，保留原文件。")
          + (downloads.skipped > 0 ? "已略过 \(downloads.skipped) 项已下载、重复或不支持的曲目。" : "")
          + "仅下载有权保存的音乐。" + (custom ? notice : "")
          + "\n保存到 \(downloads.options.folder.path)\n可在「已下载」查看进度。"
      )
    }
    .alert(
      "移除这首下载？",
      isPresented: Binding(
        get: { downloads.removing != nil }, set: { if !$0 { downloads.removing = nil } }),
      presenting: downloads.removing
    ) { item in
      Button("取消", role: .cancel) {}
      Button("只移除记录") { remove(item, false) }
      Button("移到废纸篓", role: .destructive) { remove(item, true) }
    } message: { item in
      Text(([item.file] + item.extra).map(\.path).joined(separator: "\n") + "\n保留歌单和喜欢记录。")
    }
  }
  private func remove(_ item: OfflineTrack, _ trash: Bool) {
    do { try downloads.remove(item, trash: trash) } catch { lib.notice = "未能移除下载，请检查文件权限。" }
  }
}
