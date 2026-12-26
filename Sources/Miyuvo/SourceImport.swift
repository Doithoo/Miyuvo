import SwiftUI
import UniformTypeIdentifiers

enum QualityLabel {
  static let choices = ["128k", "320k", "flac", "flac24bit"]
  static func display(_ key: String) -> String {
    switch key {
    case "128k": "128 kbps"
    case "320k": "320 kbps"
    case "flac": "FLAC"
    case "flac24bit": "FLAC 24 位"
    default: key
    }
  }
}

struct SourceSettings: View {
  @Environment(Library.self) private var lib
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.settingSpotlight) private var spotlight
  @State private var status = ""
  @State private var error = false
  @State private var inspecting: Script?
  @State private var duplicates: Set<String> = []
  @State private var removing: Script?
  @State private var expanded = false
  private func report(_ message: String, failed: Bool = false) {
    status = message
    error = failed
  }
  var body: some View {
    @Bindable var lib = lib
    Section("自定义音源") {
      SourceImportActions { message, failed in report(message, failed: failed) }.setting(.sourceImport)
      if !status.isEmpty {
        Text(status).font(.callout).foregroundStyle(error ? Color.red : Color.secondary)
          .textSelection(.enabled)
      }
      Picker("播放音源", selection: $lib.activeID) {
        Text("停用").tag("")
        ForEach(lib.scripts) { Text(lib.sourceLabel($0)).tag($0.id) }
      }.setting(.source)
      HStack {
        Text("已导入 \(lib.scripts.count) 个音源").foregroundStyle(.secondary)
        Spacer()
        if let active = lib.active {
          Button("查看来源…") { inspecting = active }
          Button("移除当前音源…") { removing = active }
        }
      }.setting(.manage)
      if let active = lib.active {
        Text(lib.health(active.id) + (duplicates.contains(active.id) ? " · 存在重复脚本" : ""))
          .foregroundStyle(.secondary)
        if lib.successes[active.id] == nil {
          Text("可在「设置 → 网络」验证音源。歌曲开始播放后，这里会显示成功时间。").font(.callout).foregroundStyle(.secondary)
        }
      }
      backupList
      Picker("首选音质", selection: $lib.quality) {
        ForEach(QualityLabel.choices, id: \.self) { Text(QualityLabel.display($0)).tag($0) }
      }.setting(.quality)
      Toggle("原平台失败时匹配其他曲库的同一版本", isOn: $lib.matchCatalogs).setting(.match)
      Text("歌单与脚本独立保存在 Miyuvo，播放无需安装 LX。请只启用可信且有权使用的音源。播放和下载时脚本可向第三方发送曲目信息，跨库匹配会将歌名和艺人发送到酷我或网易云。")
        .font(.callout)
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    .onChange(of: lib.scripts, initial: true) {
      duplicates = Script.duplicateIDs(in: lib.scripts)
    }
    .onChange(of: spotlight, initial: true) {
      if spotlight == .manage { expanded = true }
    }
    .sheet(item: $inspecting) { source in
      SourceDetails(source: source) { report($0) }
    }
    .alert(
      removing?.id == lib.active?.id ? "移除当前音源？" : "移除已导入的音源？",
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      presenting: removing
    ) { source in
      Button("取消", role: .cancel) {}
      let local = source.trashCandidate(in: lib.scripts) != nil
      if local {
        Button("仅移除音源") { remove(source) }
        Button("移除并将原文件移入废纸篓", role: .destructive) { remove(source, trash: true) }
      } else {
        Button("移除", role: .destructive) { remove(source) }
      }
    } message: { source in
      Text("将从 Miyuvo 移除「\(lib.sourceLabel(source))」。" + source.removalNote(in: lib.scripts))
    }
  }

  private func remove(_ source: Script, trash: Bool = false) {
    let label = lib.sourceLabel(source)
    do {
      if trash { try lib.removeAndTrash(source) } else { try lib.removeSource(source) }
      report("已移除「\(label)」。" + (trash ? "原文件已移入废纸篓。" : ""))
    } catch { report(error.localizedDescription, failed: true) }
  }

  @ViewBuilder private var backupList: some View {
    let primary = lib.active
    let enabled = primary.map { lib.fallbackSources(after: $0) } ?? []
    let ranks = Dictionary(uniqueKeysWithValues: enabled.enumerated().map { ($1.id, $0) })
    let others = lib.scripts.filter { $0.id != primary?.id && ranks[$0.id] == nil }
    if !enabled.isEmpty || !others.isEmpty {
      let heading = primary == nil ? "管理已导入的音源" : "备用音源 · \(enabled.count)"
      Button {
        expanded.toggle()
      } label: {
        HStack(spacing: 6) {
          Image(systemName: expanded ? "chevron.down" : "chevron.right")
            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            .frame(width: 10).accessibilityHidden(true)
          Text(heading)
          Spacer(minLength: 0)
        }.frame(minHeight: 24).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel(heading)
        .accessibilityValue(expanded ? "已展开" : "已收起")
      if expanded {
        if primary != nil {
          Text("播放或下载失败时，会依次向已勾选的音源发送歌曲信息。请只勾选可信音源。\n点击箭头调整顺序，或右键点按音源置顶、置底。")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        ForEach(enabled + others) { script in
          sourceRow(script, rank: ranks[script.id], count: enabled.count)
        }
      }
    }
  }

  private func move(_ script: Script, _ direction: FallbackMove) {
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
      lib.moveFallback(script.id, direction)
    }
  }

  private func sourceRow(_ script: Script, rank: Int?, count: Int) -> some View {
    let label = lib.sourceLabel(script)
    let health = lib.health(script.id)
    let canMoveUp = rank.flatMap { FallbackMove.up.destination(from: $0, count: count) } != nil
    let canMoveDown = rank.flatMap { FallbackMove.down.destination(from: $0, count: count) } != nil
    let buttonSize: CGFloat = 26
    return HStack(spacing: 8) {
      if lib.active != nil {
        Toggle(
          label,
          isOn: Binding(
            get: { lib.fallbackIDs.contains(script.id) },
            set: { enabled in
              if enabled {
                if !lib.fallbackIDs.contains(script.id) { lib.fallbackIDs.append(script.id) }
              } else {
                lib.fallbackIDs.removeAll { $0 == script.id }
              }
            })
        ).toggleStyle(.checkbox).lineLimit(2).layoutPriority(1).hoverHint(label)
      } else {
        Text(label).lineLimit(2).layoutPriority(1).hoverHint(label)
      }
      Spacer(minLength: 0)
      if duplicates.contains(script.id) {
        Image(systemName: "square.on.square").foregroundStyle(.secondary)
          .accessibilityLabel("脚本内容重复").hoverHint("脚本内容重复，可在来源详情中核对")
      }
      Text(lib.sourceStatus[script.id] ?? "尚未验证")
        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        .accessibilityLabel(health).hoverHint(health)
      if count > 1 {
        if let rank {
          HStack(spacing: 0) {
            Glyph("chevron.up", "上移「\(label)」", 11, diameter: buttonSize) { move(script, .up) }
              .disabled(!canMoveUp)
            Glyph("chevron.down", "下移「\(label)」", 11, diameter: buttonSize) { move(script, .down) }
              .disabled(!canMoveDown)
          }.foregroundStyle(.secondary).fixedSize()
            .accessibilityElement(children: .contain)
            .accessibilityLabel("第 \(rank + 1) 位，共 \(count) 个备用音源")
        } else {
          Color.clear.frame(width: buttonSize * 2, height: buttonSize).accessibilityHidden(true)
        }
      }
      Glyph("info.circle", "查看来源「\(label)」", 13) { inspecting = script }
        .foregroundStyle(.secondary).fixedSize()
      Glyph("trash", "移除音源「\(label)」", 12) { removing = script }
        .foregroundStyle(.secondary).fixedSize()
    }
    .contentShape(Rectangle())
    .contextMenu {
      if rank != nil, count > 1 {
        Button("上移", systemImage: "chevron.up") { move(script, .up) }.disabled(!canMoveUp)
        Button("下移", systemImage: "chevron.down") { move(script, .down) }.disabled(!canMoveDown)
        Divider()
        Button("置顶", systemImage: "arrow.up.to.line") { move(script, .first) }.disabled(!canMoveUp)
        Button("置底", systemImage: "arrow.down.to.line") { move(script, .last) }.disabled(!canMoveDown)
      }
    }
  }
}

// All entry points share the same preview, merge and duplicate handling.
struct SourceImportActions: View {
  @Environment(Library.self) private var lib
  @State private var link = false
  var guided = false
  let result: (String, Bool) -> Void

  private func read(_ file: URL? = nil) {
    do { result(try lib.importSourceBatch(from: file).message, false) }
    catch { result("无法导入音源。" + error.localizedDescription, true) }
  }

  private func file() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.javaScript, .json]
    if panel.runModal() == .OK, let url = panel.url { read(url) }
  }

  var body: some View {
    Group {
      if guided {
        VStack(spacing: 0) {
          GuideRow("从链接导入", "粘贴 HTTPS 链接，预览后再导入", "link") { link = true }
          GuideRow("选择脚本文件", "选择本机的 JavaScript 或 JSON 文件", "doc") { file() }
          GuideRow("读取 LX 音源", "从这台 Mac 上的 LX Music 复制脚本", "square.and.arrow.down") { read() }
        }
      } else {
        HStack(spacing: 8) {
          Button("从链接导入…") { link = true }
          Button("选择脚本…") { file() }
          Menu("从 LX 迁移") {
            LXPlaylistImport(result: result)
            Button("读取 LX 音源") { read() }
          }.fixedSize()
        }.buttonStyle(.bordered).fixedSize(horizontal: true, vertical: false)
      }
    }.sheet(isPresented: $link) { SourceLinkSheet { result($0, false) } }
  }
}

struct LXPlaylistImport: View {
  @Environment(Library.self) private var lib
  @State private var importing = false
  let result: (String, Bool) -> Void
  var body: some View {
    Button(importing ? "正在导入…" : "导入 LX 歌单") {
      importing = true
      Task {
        defer { importing = false }
        do { result("已导入 \(try await lib.importLX()) 个歌单。", false) }
        catch { result(error.localizedDescription, true) }
      }
    }.disabled(importing)
  }
}

private struct SourceLinkSheet: View {
  @Environment(Library.self) private var library
  @Environment(\.dismiss) private var dismiss
  var target: Script? = nil
  let imported: (String) -> Void
  @State private var editing = false
  @State private var remember = false
  @State private var link = ""
  @State private var preview: SourceDownload?
  @State private var problem: String?
  @State private var task: Task<Void, Never>?
  @FocusState private var focused: Bool
  @State private var badges: [String: String] = [:]

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(target == nil ? "从链接导入音源" : "重新加载音源").font(.title2.bold())
      if let preview {
        LabeledContent("下载自", value: preview.host).textSelection(.enabled)
        ScrollView {
          VStack(alignment: .leading, spacing: 10) {
            ForEach(preview.scripts) { script in
              let info = script.scriptInfo(script.script)
              HStack {
                Text(script.name).fontWeight(.medium).lineLimit(2)
                if let badge = badges[script.id] {
                  Text(badge).font(.caption).foregroundStyle(.secondary).fixedSize()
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
        Toggle("在本机保存完整链接，方便复制和重新加载", isOn: $remember).toggleStyle(.checkbox)
        if !SourceDownload.rememberByDefault(link) {
          Text("链接可能包含私人凭据。勾选后，完整链接会以明文保存在本机资料库中。").font(.callout).foregroundStyle(.secondary)
        }
        if preview.scripts.contains(where: {
          ($0.id == library.activeID || library.fallbackIDs.contains($0.id))
            && badges[$0.id] == "将更新"
        }) {
          Text("已启用的脚本有变更，更新后需重新启用。").foregroundStyle(.orange)
        } else if target == nil {
          Text("新增音源默认停用，重复的脚本将跳过。").font(.callout).foregroundStyle(.secondary)
        }
      } else if !editing, let saved = target?.savedLink {
        LabeledContent("来源", value: URL(string: saved)?.host ?? "已保存链接")
        if task == nil {
          Button("编辑链接") {
            editing = true
            focused = true
          }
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
          Button(target == nil ? "更换链接" : "编辑链接") {
            preview = nil
            editing = true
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
        Button(preview == nil ? "预览" : (target == nil ? "确认导入" : "确认更新")) {
          if let preview {
            do {
              let entries = preview.entries(remembering: remember ? link : nil)
              let enabledBeforePreview = Set(library.fallbackIDs + [library.activeID])
              let merge = try library.mergeSources(entries, replacing: target)
              let disabled = badges.contains {
                $0.value == "将更新" && enabledBeforePreview.contains($0.key)
              }
              imported(merge.message + (disabled ? "已更新的音源需重新启用。" : ""))
              dismiss()
            } catch { problem = error.localizedDescription }
          } else {
            load()
          }
        }.keyboardShortcut(.defaultAction).disabled(
          task != nil || link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.padding(.top, 6)
    }.padding(24).frame(width: 460).fixedSize(horizontal: false, vertical: true)
      .onAppear {
        if let saved = target?.savedLink {
          link = saved
          load()
        } else {
          focused = true
        }
      }
      .onDisappear { task?.cancel() }
  }

  private func load() {
    problem = nil
    link = link.trimmingCharacters(in: .whitespacesAndNewlines)
    task = Task {
      defer { task = nil }
      do {
        let result = try await SourceDownload.fetch(
          link, configuration: AppNetwork.shared.route.configuration())
        try Task.checkCancellation()
        let selection = try result.selected(for: target)
        remember = target?.savedLink == link || SourceDownload.rememberByDefault(link)
        let plan = try SourceMerge(existing: library.scripts, incoming: selection.scripts)
        badges = plan.badges
        preview = selection
      } catch  where Task.isCancelled { return } catch let error as Problem {
        problem = error.localizedDescription
      } catch { problem = "无法下载音源，请检查网络、代理和链接后重试。" }
    }
  }
}

private struct SourceDetails: View {
  @Environment(Library.self) private var library
  @Environment(\.dismiss) private var dismiss
  let source: Script
  let report: (String) -> Void
  @State private var reloading = false
  @State private var revealLink = false
  @State private var note = ""
  @State private var matches: [String] = []
  private var current: Script { library.scripts.first { $0.id == source.id } ?? source }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 12) {
        Image(systemName: current.isOnline ? "link" : "doc.text")
          .font(.title2).foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 3) {
          Text(library.sourceLabel(current)).font(.title2.bold()).lineLimit(2)
          Text(current.originLabel).foregroundStyle(.secondary)
        }
      }
      Divider()
      if current.isOnline {
        online
      } else if let file = current.origin?.file {
        let exists = FileManager.default.fileExists(atPath: file.path)
        pathBox(file.path)
        if !exists {
          hint("原文件已移动、已删除或无法访问。Miyuvo 中的副本仍可使用。")
        } else if case .list = current.origin {
          hint("这是共用列表。移除音源不会改动列表或其他应用中的数据。")
        } else if current.trashCandidate(in: library.scripts) != nil {
          hint("原文件与导入时一致。移除音源时，可选择将它移入废纸篓。")
        } else {
          hint("无法确认文件独立且未变更。移除音源时会保留原文件。")
        }
        Button("在访达中显示") {
          NSWorkspace.shared.activateFileViewerSelecting([file])
        }.disabled(!exists)
      } else {
        hint("旧版未记录来源。可选择当初导入的脚本或列表，核对一致后补记位置。")
        HStack {
          Button("选择原文件…") {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.javaScript, .json]
            if panel.runModal() == .OK, let file = panel.url { bind(file) }
          }
          Button("核对 LX 来源") { bind(LX.sourceFile) }
        }
      }
      if !matches.isEmpty {
        Label("脚本内容相同", systemImage: "square.on.square").font(.headline)
        Text(matches.joined(separator: "、")).foregroundStyle(.secondary).lineLimit(4)
          .textSelection(.enabled)
      }
      if !note.isEmpty { hint(note) }
      HStack {
        Spacer()
        Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }
    .padding(22).frame(width: 430, alignment: .leading).fixedSize(horizontal: false, vertical: true)
    .onChange(of: library.scripts, initial: true) {
      matches = library.duplicateLabels(for: current)
    }
    .sheet(isPresented: $reloading) {
      SourceLinkSheet(target: current) { message in
        note = message
        report(message)
        revealLink = false
      }
    }
  }

  @ViewBuilder private var online: some View {
    if case .online(let host, _) = current.origin {
      LabeledContent("下载自", value: host).lineLimit(1)
    }
    if let link = current.savedLink {
      if revealLink { pathBox(link) }
      HStack {
        Button(revealLink ? "隐藏链接" : "显示链接") { revealLink.toggle() }
        Button("复制链接") {
          NSPasteboard.general.clearContents()
          note = NSPasteboard.general.setString(link, forType: .string) ? "已复制完整链接。" : "复制失败。"
        }
        Button("重新加载…") { reloading = true }
      }
      hint("重新加载会联网预览，确认后只更新这一个音源。")
    } else {
      hint("未保存原链接。粘贴原链接后可核对并补记，只会更新这一项。")
      Button("补充原链接…") { reloading = true }
    }
  }

  private func hint(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(
      horizontal: false, vertical: true)
  }

  private func pathBox(_ text: String) -> some View {
    ScrollView {
      Text(verbatim: text).textSelection(.enabled).font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
    }.frame(height: 78).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
  }

  private func bind(_ file: URL) {
    do {
      try library.confirmOrigin(for: current, file: file)
      note = "已核对并记录文件位置。"
    } catch { note = error.localizedDescription }
  }
}
