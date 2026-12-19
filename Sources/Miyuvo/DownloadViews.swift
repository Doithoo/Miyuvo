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
        }
        Toggle("按歌单名称创建子文件夹", isOn: $store.options.grouped)
        Picker("文件命名", selection: $store.options.naming) {
          Text("歌曲名 - 艺人").tag(0)
          Text("艺人 - 歌曲名").tag(1)
          Text("歌曲名").tag(2)
        }
      }
      Section("下载任务") {
        Picker("同时下载", selection: $store.options.limit) {
          ForEach(1...4, id: \.self) { Text("\($0) 首").tag($0) }
        }
        Picker("自定义音源音质", selection: $store.options.quality) {
          Text("跟随播放设置").tag("")
          ForEach(["128k", "320k", "flac", "flac24bit"], id: \.self) { Text($0) }
        }
        Toggle("一并保存同步歌词（LRC）", isOn: $store.options.lyrics)
        Toggle("一并保存封面（JPG）", isOn: $store.options.artwork)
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
        }
        LabeledContent("音频 · \(store.records.filter(\.available).count) 首", value: store.size)
        LabeledContent(
          "歌词与附带封面",
          value: ByteCountFormatter.string(fromByteCount: store.diskUsage.extras, countStyle: .file)
        )
        LabeledContent(
          "网络响应缓存",
          value: ByteCountFormatter.string(
            fromByteCount: Int64(
              AppNetwork.shared.session.configuration.urlCache?.currentDiskUsage ?? 0),
            countStyle: .file))
        LabeledContent("下载目录可用空间", value: store.availableSpace)
        Text("仅保存可获取的歌词与封面。同名文件自动编号，更改目录不会移动已有文件。可在「已下载」中管理文件。").font(.callout).foregroundStyle(
          .secondary)
      }
    }
  }
}

struct DownloadQueueView: View {
  let store: Downloads
  @State private var expanded = false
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
                Text(job.song.name).lineLimit(1).fontWeight(.medium)
                Spacer()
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
                AppNetwork.shared.offline)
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

struct TrackDownloadButton: View {
  @Environment(\.activeAccent) private var accent
  @Environment(Library.self) var lib
  let song: Song
  var size: CGFloat = 14
  var body: some View {
    let store = lib.downloads
    if let job = store.jobs.first(where: { $0.id == song.id }) {
      Glyph(
        job.error == nil ? "arrow.down.to.line" : "exclamationmark.triangle",
        job.error == nil ? "查看下载任务" : "下载失败，查看任务", size
      ) {
        lib.go(.downloads)
      }.foregroundStyle(job.error == nil ? accent : Color.orange)
    } else if let saved = store.record(song.id), saved.available {
      Glyph("checkmark", "已下载，在 Finder 中显示", size) {
        NSWorkspace.shared.activateFileViewerSelecting([saved.file])
      }.foregroundStyle(.secondary)
    } else {
      Glyph("arrow.down", store.record(song.id) == nil ? "下载当前歌曲" : "重新下载当前歌曲", size) {
        store.ask([song])
      }.foregroundStyle(Color(nsColor: .secondaryLabelColor))
    }
  }
}

struct DownloadActions: View {
  let store: Downloads
  let song: Song
  @Environment(Library.self) private var lib
  var body: some View {
    if song.supportsDownload {
      if store.jobs.contains(where: { $0.id == song.id }) {
        Button("查看下载任务") { lib.go(.downloads) }
        Button("取消下载任务") { store.cancel(song.id) }
      } else if let item = store.record(song.id), item.available {
        if ["mp3", "m4a"].contains(item.file.pathExtension.lowercased()) {
          Button("另存带歌曲标签的副本…") { TaggedAudio.save(item, library: lib) }
        }
        Button("在 Finder 中显示下载") { NSWorkspace.shared.activateFileViewerSelecting([item.file]) }
        Button("移除下载…") { store.removing = item }
      } else {
        Button(store.record(song.id) == nil ? "下载到本机…" : "重新下载…") {
          var group: String?
          if case .list(let id) = lib.page { group = lib.data.lists.first { $0.id == id }?.name }
          if case .shelf(let item) = lib.page { group = item.title }
          store.ask([song], group: group)
        }
        if let item = store.record(song.id) {
          Button("重新定位文件…") { store.locate(item) }
          Button("移除失效记录") { try? store.remove(item, trash: false) }
        }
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
      if (songs + duplicates).contains(where: \.needsSource) && lib.active == nil {
        Button("选择音源…") { lib.showSources = true }
      } else {
        if !songs.isEmpty { Button("下载 \(songs.count) 首新录音") { downloads.enqueue(songs) } }
        if !duplicates.isEmpty {
          Button("仍下载全部 \(songs.count + duplicates.count) 首") {
            downloads.enqueue(songs + duplicates)
          }
        }
      }
    } message: { _ in
      Text(
        (downloads.duplicates.isEmpty ? downloads.estimate : "重复录音会另存副本，保留原文件。")
          + (downloads.skipped > 0 ? "已略过 \(downloads.skipped) 项已下载、重复或不支持的曲目。" : "")
          + "仅下载有权保存的音乐。自定义音源会收到曲目信息。\n保存到 \(downloads.options.folder.path)\n可在「已下载」查看进度。"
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
