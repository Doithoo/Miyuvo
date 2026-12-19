import SwiftUI
import UniformTypeIdentifiers

struct SourceSettings: View {
  @Environment(Library.self) private var lib
  @State private var link = false
  @State private var importing = false
  @State private var status = ""
  @State private var error = false
  @State private var removing: Script?
  #if DEBUG
    @State private var expanded =
      ProcessInfo.processInfo.environment["MIYUVO_SOURCE_FIXTURE"] == "1"
  #else
    @State private var expanded = false
  #endif
  private func report(_ message: String, failed: Bool = false) {
    status = message
    error = failed
  }
  private func read(_ file: URL? = nil) {
    do { report("已读取 \(try lib.importSources(from:file)) 个音源。") } catch {
      report("无法导入音源。" + error.localizedDescription, failed: true)
    }
  }
  var body: some View {
    @Bindable var lib = lib
    Section("自定义音源") {
      HStack(spacing: 8) {
        Button("从链接导入…") { link = true }
          .sheet(isPresented: $link) {
            SourceLinkSheet { count in report("已导入 \(count) 个音源。请选择要启用的音源。") }
          }
        Button("选择脚本…") {
          let panel = NSOpenPanel()
          panel.allowedContentTypes = [.javaScript, .json]
          if panel.runModal() == .OK, let url = panel.url { read(url) }
        }
        Menu("从 LX 迁移") {
          Button("导入 LX 歌单") {
            importing = true
            Task {
              defer { importing = false }
              do { report("已导入 \(try await lib.importLX()) 个歌单。") } catch {
                report(error.localizedDescription, failed: true)
              }
            }
          }.disabled(importing)
          Button("读取 LX 音源") { read() }
        }.fixedSize()
      }.buttonStyle(.bordered).fixedSize(horizontal: true, vertical: false)
      if !status.isEmpty {
        Text(status).font(.callout).foregroundStyle(error ? Color.red : Color.secondary)
          .textSelection(.enabled)
      }
      Picker("自定义音源", selection: $lib.activeID) {
        Text("停用").tag("")
        ForEach(lib.scripts) { Text(lib.sourceLabel($0)).tag($0.id) }
      }
      HStack {
        Text("已导入 \(lib.scripts.count) 个音源").foregroundStyle(.secondary)
        Spacer()
        if let active = lib.active {
          Button("移除当前音源…") { removing = active }
        }
      }
      if let active = lib.active {
        Text(lib.health(active.id)).foregroundStyle(.secondary)
        if lib.successes[active.id] == nil {
          Text("在「设置 → 网络」测试取址，再双击一首歌。实际起播后这里会显示成功时间。").font(.callout).foregroundStyle(.secondary)
        }
      }
      if !otherSources.isEmpty {
        DisclosureGroup(
          lib.active == nil ? "管理已导入的音源" : "备用音源 · \(enabledIDs.count)", isExpanded: $expanded
        ) {
          if lib.active != nil {
            Text("只勾选你信任的音源。取址失败时会按顺序向它们发送歌曲信息。取消勾选会保留音源。")
              .font(.callout).foregroundStyle(.secondary)
          }
          ForEach(otherSources) { script in
            sourceRow(script)
          }
        }
      }
      Picker("首选音质", selection: $lib.quality) {
        ForEach(["128k", "320k", "flac", "flac24bit"], id: \.self) { Text($0) }
      }
      Toggle("原平台失败时匹配其他曲库的同一版本", isOn: $lib.matchCatalogs)
      Text("歌单与脚本独立保存在 Miyuvo，播放无需安装 LX。请只启用可信且有权使用的音源。播放时脚本可向第三方发送曲目信息，跨库匹配会将歌名和艺人发送到酷我或网易云。")
        .font(.callout)
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    .alert(
      removing?.id == lib.active?.id ? "移除当前音源？" : "移除已导入的音源？",
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      presenting: removing
    ) { source in
      Button("取消", role: .cancel) {}
      Button("移除", role: .destructive) {
        let label = lib.sourceLabel(source)
        do {
          try lib.removeSource(source)
          report("已移除「\(label)」。")
        } catch { report(error.localizedDescription, failed: true) }
      }
    } message: { source in
      Text("将从 Miyuvo 移除「\(lib.sourceLabel(source))」。原始文件会保留。")
    }
  }
  private var enabledIDs: [String] {
    lib.fallbackIDs.filter { $0 != lib.activeID }
  }

  private var otherSources: [Script] {
    let order = enabledIDs
    let primary = lib.active?.id
    return lib.scripts.filter { $0.id != primary }.sorted {
      (order.firstIndex(of: $0.id) ?? Int.max) < (order.firstIndex(of: $1.id) ?? Int.max)
    }
  }

  private func sourceRow(_ script: Script) -> some View {
    let label = lib.sourceLabel(script)
    let health = lib.health(script.id)
    return HStack(spacing: 8) {
      if lib.active != nil {
        Toggle(
          label,
          isOn: Binding(
            get: { lib.fallbackIDs.contains(script.id) },
            set: { enabled in
              lib.fallbackIDs.removeAll { $0 == script.id }
              if enabled { lib.fallbackIDs.append(script.id) }
            })
        ).toggleStyle(.checkbox).lineLimit(2).layoutPriority(1).hoverHint(label)
      } else {
        Text(label).lineLimit(2).layoutPriority(1).hoverHint(label)
      }
      Spacer(minLength: 0)
      Text(health).font(.caption).foregroundStyle(.secondary).lineLimit(1).hoverHint(health)
      if lib.active != nil, lib.fallbackIDs.contains(script.id), enabledIDs.first != script.id {
        Button("置顶") {
          lib.fallbackIDs.removeAll { $0 == script.id }
          lib.fallbackIDs.insert(script.id, at: 0)
        }.fixedSize()
      }
      Glyph("trash", "移除音源「\(label)」", 12) { removing = script }
        .foregroundStyle(.secondary).fixedSize()
    }
  }
}

private struct SourceLinkSheet: View {
  @Environment(Library.self) private var library
  @Environment(\.dismiss) private var dismiss
  let imported: (Int) -> Void
  @State private var link = ""
  @State private var preview: SourceDownload?
  @State private var problem: String?
  @State private var task: Task<Void, Never>?
  @FocusState private var focused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("从链接导入音源").font(.title2.bold())
      if let preview {
        LabeledContent("下载自", value: preview.host).textSelection(.enabled)
        ScrollView {
          VStack(alignment: .leading, spacing: 10) {
            ForEach(preview.scripts) { script in
              let info = script.scriptInfo(script.script)
              HStack {
                Text(script.name).fontWeight(.medium).lineLimit(2)
                if library.scripts.contains(where: { $0.id == script.id }) {
                  Text("已导入").font(.caption).foregroundStyle(.secondary)
                }
              }
              let detail = ["version", "author"].compactMap { info[$0] }.filter { !$0.isEmpty }
              if !detail.isEmpty {
                Text(detail.joined(separator: " · ")).foregroundStyle(.secondary).lineLimit(1)
              }
            }
          }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
        }.frame(height: min(195, CGFloat(preview.scripts.count) * 65 + 12))
          .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
        Text("仅导入你信任的脚本。启用后，脚本可联网并发送曲目信息。").font(.callout).foregroundStyle(.secondary)
        if let active = library.active,
          preview.scripts.contains(where: { $0.id == active.id && $0.script != active.script })
        {
          Text("当前音源有变更，更新后需重新启用。").foregroundStyle(.orange)
        } else {
          Text("新音源默认停用。导入后可在「自定义音源」中选择。").font(.callout).foregroundStyle(.secondary)
        }
      } else {
        HStack {
          TextField("HTTPS 音源链接", text: $link).textFieldStyle(.roundedBorder)
            .focused($focused).onChange(of: link) { problem = nil }
          Button("粘贴") {
            if let text = NSPasteboard.general.string(forType: .string) {
              link = text.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
              problem = "剪贴板里没有文本链接。"
            }
          }
        }.disabled(task != nil)
        Text("支持 LX 脚本直链、GitHub 文件页和 user_api.json。\n文件上限 4 MB，预览时不会执行脚本。")
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      if let problem {
        Text(problem).foregroundStyle(.red).font(.callout).fixedSize(
          horizontal: false, vertical: true)
      }
      HStack {
        if preview != nil {
          Button("更换链接") {
            preview = nil
            problem = nil
            focused = true
          }
        } else if task != nil {
          ProgressView().controlSize(.small)
          Text("正在读取音源…").foregroundStyle(.secondary)
        }
        Spacer()
        Button("取消") {
          task?.cancel()
          dismiss()
        }.keyboardShortcut(.cancelAction)
        Button(preview.map { "导入 \($0.scripts.count) 个音源" } ?? "预览") {
          if let preview {
            do {
              try library.mergeSources(preview.scripts)
              imported(preview.scripts.count)
              dismiss()
            } catch { problem = "保存失败，请检查资料库是否可写。" }
          } else {
            load()
          }
        }.keyboardShortcut(.defaultAction).disabled(
          task != nil || link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.padding(.top, 6)
    }.padding(24).frame(width: 460).fixedSize(horizontal: false, vertical: true)
      .onAppear { focused = true }
      .onDisappear { task?.cancel() }
  }

  private func load() {
    problem = nil
    task = Task {
      defer { task = nil }
      do {
        let result = try await SourceDownload.fetch(
          link, configuration: AppNetwork.shared.route.configuration())
        try Task.checkCancellation()
        preview = result
      } catch  where Task.isCancelled { return } catch let error as Problem {
        problem = error.localizedDescription
      } catch { problem = "无法下载音源，请检查网络、代理和链接后重试。" }
    }
  }
}
