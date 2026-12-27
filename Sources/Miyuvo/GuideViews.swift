import SwiftUI

struct GuideRow: View {
  let title: String
  let subtitle: String
  let symbol: String
  let action: () -> Void

  init(_ title: String, _ subtitle: String, _ symbol: String, action: @escaping () -> Void) {
    self.title = title
    self.subtitle = subtitle
    self.symbol = symbol
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      HStack(spacing: 13) {
        Image(systemName: symbol).font(.system(size: 19, weight: .regular))
          .frame(width: 26).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text(title).font(.system(size: 14, weight: .medium))
          Text(subtitle).font(.callout).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 4)
        Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium))
          .foregroundStyle(.tertiary).accessibilityHidden(true)
      }.padding(.horizontal, 14).frame(minHeight: 58)
    }.buttonStyle(ControlButtonStyle(shape: RoundedRectangle(cornerRadius: 12)))
      .accessibilityLabel(title).accessibilityHint(subtitle)
  }
}

struct Welcome: View {
  @Environment(Library.self) private var library
  var body: some View {
    let guide = library.guide
    VStack(spacing: 0) {
      Image(nsImage: NSApp.applicationIconImage).resizable().scaledToFit()
        .frame(width: 90, height: 90).accessibilityHidden(true)
      Text(GuidePage.welcome.title).font(.system(size: 25, weight: .bold)).padding(.top, 6)
      Text("今天，想从哪里开始听？").foregroundStyle(.secondary).padding(.top, 6)
      VStack(spacing: 0) {
        if !AppNetwork.shared.offline {
          GuideRow("探索公开音乐", "打开 Audius 本周热榜，无需配置音源", "headphones") {
            guide.close(.explore)
          }
          separator
        }
        GuideRow("添加本地音乐", "选择 Mac 上的音频文件或文件夹", "folder") {
          guide.close(.local)
        }
        separator
        GuideRow("配置播放音源", "导入可信脚本，选择并测试音源", "waveform") {
          guide.show(.setup)
        }
      }
      .padding(4).background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 16))
      .padding(.vertical, 20)
      HStack {
        Button("迁移歌单或恢复备份…") { guide.show(.migration) }
          .buttonStyle(.link)
        Spacer()
        Button("稍后设置") { guide.close() }.keyboardShortcut(.cancelAction)
      }.padding(.horizontal, 5)
    }.padding(.horizontal, 28).padding(.top, 19).padding(.bottom, 25).frame(width: 454)
  }

  private var separator: some View {
    Divider().opacity(0.55).padding(.leading, 53).padding(.trailing, 14)
  }
}

struct SourceRequired: View {
  @Environment(Library.self) private var library
  var body: some View {
    let guide = library.guide
    VStack(alignment: .leading, spacing: 14) {
      Image(systemName: "waveform").font(.system(size: 29, weight: .light))
      Text(GuidePage.required.title).font(.title2.bold())
      if let song = guide.requested {
        Text([song.name, song.artist].filter { !$0.isEmpty }.joined(separator: " · "))
          .lineLimit(2).fontWeight(.medium)
      }
      Text("当前平台提供曲目信息。播放这首歌还需要启用兼容音源，也可以先听无需配置的公开音乐。")
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Button("取消") { guide.close() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("探索公开音乐") { guide.close(.explore) }.disabled(AppNetwork.shared.offline)
        Button("配置播放音源") { guide.show(.setup) }.keyboardShortcut(.defaultAction)
      }.padding(.top, 6)
    }.padding(26).frame(width: 444)
  }
}

struct GuideHelp: View {
  let page: GuidePage
  @Environment(Library.self) private var library
  @State private var status = ""
  private var guide: Guide { library.guide }
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(page.title).font(.title2.bold())
        Spacer()
      }.padding(.horizontal, 24).padding(.vertical, 18)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: page == .quick ? 12 : 16) {
          switch page {
          case .quick: quick
          case .faq: faq
          case .keys:
            VStack(alignment: .leading, spacing: 9) { WindowShortcuts(aligned: true) }
            Button("设置全局快捷键…") { guide.close(.settings(.global)) }
          case .changes: GuideChanges()
          case .license: LicenseInfo()
          case .feedback: feedback
          case .migration: migration
          default: EmptyView()
          }
          if !status.isEmpty && page != .quick {
            Text(status).font(.callout).foregroundStyle(.secondary)
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(
          .vertical, 16)
      }.id(page).textSelection(.enabled)
      Divider()
      HStack {
        if guide.canReturn {
          Button("返回") { guide.back() }
        } else if page != .quick {
          Button("快速入门") { guide.show(.quick) }
        }
        Spacer()
        Button("完成") { guide.close() }.keyboardShortcut(.cancelAction)
      }.padding(.horizontal, 24).padding(.vertical, 14)
    }.frame(width: 516, height: page == .migration ? 370 : 498)
      .onChange(of: page) { status = "" }
  }

  private func paragraph(_ title: String, _ text: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title).font(.headline)
      Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder private var quick: some View {
    paragraph("播放第一首歌", "将文件或文件夹拖到主窗口，或选一首公开曲目。单击选中，双击或按回车播放。")
    HStack {
      Button("添加本地音乐…") { guide.close(.local) }
      Group {
        Button("公开音乐") { guide.close(.explore) }
        Button("网络电台") { guide.close(.radio) }
      }.disabled(AppNetwork.shared.offline)
    }
    paragraph("搜索与播放", "按 ⌘F 选择搜索平台。主页、歌单广场和排行榜使用独立的浏览平台。部分平台只提供曲目信息，播放时需要启用兼容音源。")
    HStack {
      Button("配置播放音源…") { guide.show(.setup) }
      Button("迁移与恢复…") { guide.show(.migration) }
    }
    paragraph("听歌与看词", "点击播放条的封面或歌名展开歌词。在右上角切换律动样式，按 Esc 返回。用歌曲右键菜单整理歌单，按 ⌘4 查看播放队列。")
    paragraph("操作提示", status.isEmpty ? "初次使用时显示简短提示。可随时关闭，或重新体验。" : status)
    HStack {
      Button("重新显示操作提示") {
        guide.resetTips()
        status = "下次使用相应功能时，将重新显示提示。"
      }
      Button("关闭操作提示") {
        guide.disableTips()
        status = "已关闭操作提示。"
      }.disabled(!guide.hasTips)
    }
  }

  @ViewBuilder private var migration: some View {
    paragraph("从 LX Music 导入", "读取这台 Mac 上的歌单并合并到资料库，保留原文件。歌单不含音频，音源脚本需要单独导入。")
    HStack {
      LXPlaylistImport { message, _ in status = message }
      Button("导入音源…") { guide.show(.setup) }
    }
    Divider()
    paragraph("已有 Miyuvo 备份", "在「备份与恢复」中选择 JSON 文件。预览后可合并或替换资料库，音频和脚本不会被备份覆盖。")
    Button("打开备份与恢复…") { guide.close(.settings(.backup)) }
  }

  @ViewBuilder private var faq: some View {
    paragraph(
      "搜得到歌曲，为什么不能播放？", "部分平台只提供曲目信息。请检查是否开启了离线播放，或在「播放音源与导入」里选择兼容的音源。Audius 公开曲目、网络电台和本地音乐无需另配音源。")
    Button("配置播放音源…") { guide.show(.setup) }
    paragraph(
      "导入了脚本，为什么仍然无法播放？", "新脚本默认停用。请确认来源可信，再手动启用。测试取址成功仅说明拿到了地址。若仍失败，可在「设置 → 播放」查看诊断、调整音质或添加备用音源。")
    Button("检查网络与代理…") { guide.close(.settings(.proxy)) }
    paragraph("怎样离线听歌？", "在歌曲菜单中选择「下载到本机」，仅保存有权下载的音乐。按 ⌘5 查看进度与文件夹，完成后在「播放」菜单启用离线播放。")
    paragraph("为什么关掉窗口还有声音？", "选择在后台运行时，菜单栏仍可控制播放。按 ⌘Q 完全退出，在「设置 → 通用」中可以更改关闭行为。")
  }

  @ViewBuilder private var feedback: some View {
    paragraph("写下听后感", "你最常在什么时候打开 Miyuvo？哪些细节让你愿意继续用，哪些地方让你觉得不顺手？")
    HStack(spacing: 18) {
      feedbackLink("写评价", "review")
      feedbackLink("报告问题", "bug")
      feedbackLink("提建议", "idea")
    }
    Divider()
    paragraph("提交前请留意", "以上链接会在浏览器中打开 GitHub。登录后由你提交，内容公开可见。请隐去个人信息、本机路径、音源链接和脚本。")
    paragraph("先在本机整理", "复制一份带版本号的空白模板，记录操作步骤和实际体验。不会自动发送任何内容。")
    HStack {
      Button("复制反馈模板") {
        let version =
          Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
          "Miyuvo " + version + "\n\n操作步骤\n\n预期效果\n\n实际体验或建议\n", forType: .string)
        status = "模板已复制，未发送任何信息。"
      }
    }
  }

  @ViewBuilder private func feedbackLink(_ title: String, _ template: String) -> some View {
    if let url = URL(string: "https://github.com/\(Distribution.repo)/issues/new?template=\(template).md") {
      Link(destination: url) {
        Label(title, systemImage: "arrow.up.right")
      }
    }
  }
}

struct LicenseInfo: View {
  static func sourceURL(version: String?) -> URL {
    let fields = version?.components(separatedBy: ".") ?? []
    guard let version, fields.count == 3,
      fields.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } })
    else {
      return ProjectLink.repository.url
    }
    return ProjectLink.repository.url.appending(path: "tree/v" + version)
  }

  private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
  @State private var showLicense = false

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Miyuvo " + (version ?? "") + "  ·  AGPL-3.0-only").font(.headline)
      Text("Copyright © 2026 Miyuvo contributors").foregroundStyle(.secondary)
      Text("你可以使用、修改和再分发本软件。分发安装包时，须按许可提供对应源码。修改版如支持远程网络交互，须向通过网络与其交互的用户显著提供免费获取对应源码的途径。")
      Text("本软件按现状提供，在法律允许的范围内不提供担保。第三方音乐、歌词、封面和音源脚本由各自的权利人授权。")
        .foregroundStyle(.secondary)
      HStack(spacing: 18) {
        Link("查看本版源码 ↗", destination: Self.sourceURL(version: version))
        if let file = Bundle.main.url(forResource: "COPYRIGHT", withExtension: "md") {
          Button("在访达中显示许可文件") {
            NSWorkspace.shared.activateFileViewerSelecting([file])
          }.buttonStyle(.link)
        }
      }
      DisclosureGroup("阅读 GNU AGPL 第 3 版全文", isExpanded: $showLicense) {
        if showLicense {
          if let url = Bundle.main.url(forResource: "LICENSE", withExtension: nil),
            let license = try? String(contentsOf: url, encoding: .utf8)
          {
            Text(verbatim: license).font(.callout).fixedSize(horizontal: false, vertical: true)
              .padding(.top, 8)
          } else {
            Link("在线阅读许可全文 ↗", destination: URL(string: "https://www.gnu.org/licenses/agpl-3.0.html")!)
          }
        }
      }
    }.fixedSize(horizontal: false, vertical: true)
  }
}

private struct GuideChanges: View {
  @State private var entries = [String]()
  var body: some View {
    LazyVStack(alignment: .leading, spacing: 20) {
      ForEach(entries.indices, id: \.self) { index in
        let entry = entries[index].split(separator: "\n", maxSplits: 1)
        if let title = entry.first { Text(String(title)).font(.headline) }
        if entry.count == 2 {
          Text(entry[1].trimmingCharacters(in: .whitespacesAndNewlines)).foregroundStyle(.secondary)
        }
      }
    }.onAppear {
      if let file = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md"),
        let markdown = try? String(contentsOf: file, encoding: .utf8)
      {
        entries = markdown.components(separatedBy: "\n## ").dropFirst().map {
          $0.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "\n- ", with: "\n\n• ")
        }
      }
      if entries.isEmpty { entries = ["请在项目的 CHANGELOG.md 中查看更新记录。"] }
    }
  }
}
