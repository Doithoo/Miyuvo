import SwiftUI

enum GuidePage: String {
  case welcome, quick, setup, keys, faq, changes, feedback, license
  case migration, required, manager

  var title: String {
    switch self {
    case .welcome: "欢迎使用 Miyuvo"
    case .quick: "快速入门"
    case .setup: "播放音源配置指南"
    case .keys: "键盘快捷键"
    case .faq: "常见问题"
    case .changes: "版本更新记录"
    case .feedback: "反馈与建议"
    case .license: "开源许可与源码"
    case .migration: "迁移与恢复"
    case .required: "这首歌曲需要播放音源"
    case .manager: "播放音源与导入"
    }
  }
}

enum GuideTip: String, CaseIterable {
  case search, tracks, playback, immersive, download

  var text: String {
    switch self {
    case .search: "选择搜索平台，或选「我的音乐」只查本机。"
    case .tracks: "单击选中歌曲，双击或按回车播放。"
    case .playback: "点底部封面或歌名，展开正在播放与歌词。"
    case .immersive: "在右上角切换光柱、立体、琴弦和极简四种样式。"
    case .download: "在「已下载」查看文件，在「播放」菜单开启离线播放。"
    }
  }
  var symbol: String {
    switch self {
    case .search: "magnifyingglass"
    case .tracks: "cursorarrow.click"
    case .playback: "arrow.up.left.and.arrow.down.right"
    case .immersive: "waveform"
    case .download: "tray.and.arrow.down"
    }
  }
}

@MainActor @Observable final class Guide {
  enum Action: Equatable {
    case local, explore, radio, search
    case settings(Setting)
    case retry(Song)
  }
  private let defaults: UserDefaults?
  private(set) var page = GuidePage.welcome
  var presented = false
  private(set) var requested: Song?
  private(set) var resumeRequested = false
  private var history = [GuidePage]()
  var canReturn: Bool { !history.isEmpty }
  var setting: Setting?
  private var action: Action?
  private(set) var tip: GuideTip?
  private var remaining: Set<GuideTip> {
    didSet { defaults?.set(remaining.map(\.rawValue).sorted(), forKey: "guideTips") }
  }

  init(defaults: UserDefaults?) {
    self.defaults = defaults
    remaining = Set((defaults?.stringArray(forKey: "guideTips") ?? []).compactMap(GuideTip.init))
  }

  // Keep the original flag. No new prompts for existing or migrated libraries.
  func firstLaunch(empty: @autoclosure () -> Bool) {
    guard defaults?.bool(forKey: "welcomed") == false else { return }
    defaults?.set(true, forKey: "welcomed")
    guard empty(), !presented else { return }
    resetTips()
    open(.welcome)
  }

  func open(_ page: GuidePage, requested: Song? = nil) {
    guard !presented else { return }
    self.requested = requested
    resumeRequested = page == .required && requested != nil
    action = nil
    history.removeAll()
    tip = nil
    self.page = page
    presented = true
  }

  func show(_ page: GuidePage) {
    if let index = history.firstIndex(of: page) {
      history.removeSubrange(index...)
    } else {
      history.append(self.page)
    }
    self.page = page
  }

  func back() {
    if let last = history.popLast() { page = last }
  }

  func close(_ action: Action? = nil) {
    self.action = action
    presented = false
  }

  func takeAction() -> Action? {
    defer {
      action = nil
      requested = nil
      resumeRequested = false
      history.removeAll()
    }
    return action
  }

  func resetTips() {
    tip = nil
    remaining = Set(GuideTip.allCases)
  }

  var hasTips: Bool { !remaining.isEmpty }
  func disableTips() {
    tip = nil
    remaining = []
  }

  func offer(_ value: GuideTip) {
    guard !presented, remaining.contains(value), tip != value else { return }
    tip = value
  }

  func displayed(_ value: GuideTip) {
    if tip == value { remaining.remove(value) }
  }

  func clearTip() { tip = nil }

  func dismiss(_ value: GuideTip) {
    if tip == value { tip = nil }
  }
}

extension Library {
  func prepareGuide() {
    guide.firstLaunch(
      empty: notice == nil && data.lists.isEmpty && scripts.isEmpty && !hasMusic && data.last == nil
        && data.moments?.isEmpty != false && data.listens?.isEmpty != false)
  }

  func explorePublicMusic() {
    // A direct destination keeps the user's preferred search and browsing platforms intact.
    if let chart = Shelf.highlights(.audius).first { go(.shelf(chart)) }
  }
}

enum ProjectLink: CaseIterable {
  case website, guide, repository

  var title: String {
    switch self {
    case .website: "官方网站"
    case .guide: "在线使用指南"
    case .repository: "GitHub 仓库"
    }
  }

  var url: URL {
    switch self {
    case .website: URL(string: "https://doithoo.github.io/Miyuvo/")!
    case .guide: Self.website.url.appending(path: "guide.html")
    case .repository: URL(string: "https://github.com/\(Distribution.repo)")!
    }
  }
}

struct GuideCommands: Commands {
  let library: Library
  let showMain: () -> Void
  var body: some Commands {
    CommandGroup(replacing: .help) {
      entry(.welcome)
      entry(.quick)
      entry(.setup)
      entry(.keys)
      Divider()
      entry(.faq)
      entry(.changes)
      entry(.feedback)
      entry(.license)
      Divider()
      ForEach(ProjectLink.allCases, id: \.self) { link in
        Button(link.title) { NSWorkspace.shared.open(link.url) }
      }
    }
  }
  private func entry(_ page: GuidePage) -> some View {
    Button(page.title + "…") {
      showMain()
      library.searchFocus.dismiss()
      library.guide.open(page)
    }.disabled(library.guide.presented || library.showCreate || library.ruleDraft != nil)
  }
}

struct GuidePresentation: ViewModifier {
  @Environment(Library.self) private var library
  @Environment(Player.self) private var player
  @Environment(\.openSettings) private var settings
  @AppStorage("settingsTab") private var tab = SettingsTab.general

  func body(content: Self.Content) -> some View {
    @Bindable var guide = library.guide
    content.sheet(isPresented: $guide.presented, onDismiss: finish) {
      Group {
        switch guide.page {
        case .welcome: Welcome()
        case .setup: SourceGuide()
        case .required: SourceRequired()
        case .manager: SourcePanel()
        default: GuideHelp(page: guide.page)
        }
      }.environment(library).environment(player)
    }
  }

  private func finish() {
    switch library.guide.takeAction() {
    case .local: library.chooseFiles()
    case .explore: library.explorePublicMusic()
    case .radio: library.go(.radio)
    case .search: library.focusSearch()
    case .settings(let target):
      library.guide.setting = target
      tab = target.tab
      settings()
    case .retry(let song):
      guard player.current == song, !player.playing, !player.waiting,
        library.active != nil, !AppNetwork.shared.offline
      else { return }
      player.toggle()
    case nil: break
    }
  }
}

// The message never takes keyboard focus or intercepts clicks on the content below.
struct GuideBubble: View {
  @Environment(Library.self) private var library
  let search: Bool
  var body: some View {
    let guide = library.guide
    if let tip = guide.tip, (tip == .search) == search,
      search == library.searchFocus.showingPanel, library.notice == nil, !guide.presented
    {
      HStack(spacing: 8) {
        Label(tip.text, systemImage: tip.symbol)
          .font(.callout).fixedSize(horizontal: false, vertical: true)
          .allowsHitTesting(false)
        Glyph("xmark", "关闭提示", 10) { guide.dismiss(tip) }.foregroundStyle(.secondary)
      }
      .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 4)
      .background {
        RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.regularMaterial)
          .allowsHitTesting(false)
      }
      .overlay(
        RoundedRectangle(cornerRadius: 13).strokeBorder(.primary.opacity(0.08)).allowsHitTesting(
          false)
      )
      .task(id: tip) {
        guide.displayed(tip)
        if !NSWorkspace.shared.isVoiceOverEnabled {
          try? await Task.sleep(for: .seconds(6))
          if !Task.isCancelled { guide.dismiss(tip) }
        }
      }
    }
  }
}
