import SwiftUI

struct LinkImportButton: View {
  @State private var showing = false
  @State private var imported = false
  var body: some View {
    Button(imported ? "已导入" : "从链接导入…") {
      imported = false
      showing = true
    }
    .sheet(isPresented: $showing) { SourceLinkSheet(imported: $imported) }
    .task(id: imported) {
      guard imported else { return }
      try? await Task.sleep(for: .seconds(3))
      if !Task.isCancelled { imported = false }
    }
  }
}

private struct SourceLinkSheet: View {
  @Environment(Library.self) private var library
  @Environment(\.dismiss) private var dismiss
  @Binding var imported: Bool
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
              imported = true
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
