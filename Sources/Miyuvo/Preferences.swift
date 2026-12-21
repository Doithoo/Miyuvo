import MiyuvoNetwork
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
  case general, playback, sound, lyrics, downloads, keys, library, sync, network, updates
  var id: Self { self }
  var item: (String, String, String) {
    switch self {
    case .general:
      return (
        "通用", "gearshape",
        "外观 主题 音乐 律动 光柱 琴弦 波形 动效 搜索范围 曲库 浏览平台 主页 歌单广场 排行榜 网易云 酷我 酷狗 QQ音乐 综合搜索 Audius 我的音乐 搜索历史 搜索记录 菜单栏 聚焦 清空 关闭 主窗口 后台 退出"
      )
    case .playback: return ("播放", "play.circle", "LX 音源 音质 导入 随机 队列 屏蔽 跳过 耳机")
    case .lyrics: return ("歌词", "captions.bubble", "桌面 译文 字号 左对齐 居中 右对齐 时间 锁定 校准 菜单栏")
    case .sound: return ("音效", "slider.horizontal.3", "输出 倍速 均衡 淡入淡出 无缝")
    case .downloads: return ("下载", "tray.and.arrow.down", "离线 目录 歌词 封面 储存 文件 空间")
    case .library: return ("资料库", "books.vertical", "备份 恢复 导入 导出 位置 歌单")
    case .keys: return ("快捷键", "keyboard", "全局 快捷键 按键 录制")
    case .sync: return ("设备同步", "arrow.triangle.2.circlepath.icloud", "配对 共享 iCloud 续听")
    case .network: return ("网络", "network", "代理 连接 测试")
    case .updates: return ("更新", "arrow.triangle.2.circlepath", "版本 升级 GitHub")
    }
  }
}
enum Appearance: String, CaseIterable {
  case system = "跟随系统"
  case light = "浅色"
  case dark = "深色"
  var scheme: ColorScheme? {
    switch self {
    case .system: return nil
    case .light: return .light
    case .dark: return .dark
    }
  }
}

struct Preferences: View {
  @Environment(Library.self) private var library
  @Environment(Player.self) private var player
  @AppStorage("appearance") private var appearance = Appearance.system
  @AppStorage("showStatusPlayer") private var showStatusPlayer = true
  @AppStorage("mainCloseAction") private var closeAction = MainCloseAction.ask
  @AppStorage("showArtists") var showArtists = true
  @AppStorage("showRecords") var showRecords = true
  @AppStorage("pulseStyle") private var pulseStyle = PulseStyle.columns
  @AppStorage("showAlbums") private var albums = false
  @AppStorage("settingsTab") private var tab = SettingsTab.general

  @AppStorage("searchOnLaunch") private var searchOnLaunch = false
  @AppStorage("clearSearch") private var clearSearch = false
  @State private var keyword = ""
  var body: some View {
    let choices = SettingsTab.allCases.filter {
      keyword.isEmpty || ($0.item.0 + " " + $0.item.2).localizedCaseInsensitiveContains(keyword)
    }
    #if DEBUG
      let preview =
        ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] == nil
        ? nil
        : ProcessInfo.processInfo.environment["MIYUVO_PAGE"].flatMap {
          SettingsTab(rawValue: String($0.dropFirst(4)))
        }
      let selected = preview ?? (choices.contains(tab) ? tab : choices.first)
    #else
      let selected = choices.contains(tab) ? tab : choices.first
    #endif
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 6) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField("搜索设置", text: $keyword).textFieldStyle(.plain)
          if !keyword.isEmpty {
            Button {
              keyword = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }.buttonStyle(.plain).controlHint("清除筛选")
          }
        }.padding(8).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9))
        ScrollView {
          VStack(spacing: 3) {
            ForEach(choices) { value in
              Button {
                tab = value
                keyword = ""
              } label: {
                SidebarRowLabel(
                  location: .settings, icon: value.item.1, title: value.item.0,
                  selected: selected == value)
              }.buttonStyle(.plain).accessibilityAddTraits(selected == value ? .isSelected : [])
            }
          }
        }
      }.padding(14).frame(width: 178).background(.thinMaterial)
      Divider()
      if let selected {
        VStack(alignment: .leading, spacing: 0) {
          Text(selected.item.0).font(.title2.bold()).padding(.leading, 21).padding(.top, 14)
          pane(selected).id(selected)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      } else {
        ContentUnavailableView("未找到相关设置", systemImage: "magnifyingglass")
      }
    }.formStyle(.grouped).toggleStyle(.switch)
      .frame(width: 726, height: 586).preferredColorScheme(appearance.scheme)
  }
  @ViewBuilder private func pane(_ selection: SettingsTab) -> some View {
    @Bindable var library = library
    @Bindable var player = player
    switch selection {
    case .keys: Form { KeySettings() }
    case .sync: SyncSettings()
    case .lyrics: LyricSettings()
    case .general:
      Form {
        Section("显示") {
          Picker("外观", selection: $appearance) {
            ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue) }
          }.pickerStyle(.segmented)
          Picker("本地音乐", selection: $albums) {
            Text("歌曲列表").tag(false)
            Text("专辑封面").tag(true)
          }
          Toggle("播放时显示音乐律动", isOn: $player.showPulse)
          Picker("沉浸播放样式", selection: $pulseStyle) {
            Text("光柱").tag(PulseStyle.columns)
            Text("琴弦").tag(PulseStyle.strings)
            Text("极简").tag(PulseStyle.minimal)
          }.pickerStyle(.segmented).disabled(!player.showPulse)
        }
        Section("侧边栏与主页") {
          HomeSettings()
          Toggle("艺人", isOn: $showArtists)
          Toggle("专辑", isOn: $showRecords)
        }
        Section("快捷控制") {
          Toggle("在菜单栏显示播放器", isOn: $showStatusPlayer)
          Picker("点击主窗口关闭按钮时", selection: $closeAction) {
            Text("每次询问").tag(MainCloseAction.ask)
            Text("在后台继续播放").tag(MainCloseAction.background)
            Text("退出 Miyuvo").tag(MainCloseAction.quit)
          }
          if !showStatusPlayer && closeAction != .quit {
            Text("选择在后台运行时，会暂时显示菜单栏播放器，直到重新打开主窗口。")
              .font(.callout).foregroundStyle(.secondary)
          }
        }
        Section("搜索与浏览") {
          Toggle(
            "离线播放",
            isOn: Binding(
              get: { AppNetwork.shared.offline }, set: { AppNetwork.shared.offline = $0 }))
          Picker("搜索范围", selection: $library.provider) {
            ForEach(Provider.allCases) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.menu)
          Picker("浏览平台", selection: $library.browseSource) {
            ForEach(ShelfSource.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.menu)
          Text("浏览平台用于主页、歌单广场和排行榜。选择综合搜索时，关键词将发送至五个在线平台。")
            .font(.callout).foregroundStyle(.secondary)

          Toggle("启动后聚焦搜索框", isOn: $searchOnLaunch)
          Toggle("提交搜索后清空输入框", isOn: $clearSearch)
          Toggle("在本机保留最近 \(Library.searchHistoryLimit) 条搜索历史", isOn: $library.rememberSearch)
            .hoverHint("只保存已提交的搜索，关闭后清空历史。")
          if !library.history.isEmpty { Button("清空搜索历史") { library.clearSearchHistory() } }
        }
        Section {
          LabeledContent(
            "Miyuvo · 觅悠",
            value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
        }
      }
    case .playback:

      Form {
        Section("播放控制") {
          LabeledContent("音量") {
            Slider(value: $player.volume, in: 0...1).frame(width: 175).accessibilityLabel("音量")
            Text(player.volume, format: .percent.precision(.fractionLength(0)))
              .monospacedDigit().frame(width: 44, alignment: .trailing)
          }
          Picker("循环模式", selection: $player.loop) {
            ForEach([LoopMode.off, .all, .one], id: \.self) { Text($0.label) }
          }
          Toggle("随机播放", isOn: $player.shuffle)
          Toggle("提前缓冲下一首", isOn: $player.prepareOnline)
          Text("曲末约 10 秒将下一首信息发送给当前音源，预读音频会消耗流量。交叉渐变仅在音频就绪时生效。").font(.callout).foregroundStyle(
            .secondary)
          Toggle("退出时记住播放队列和进度", isOn: $player.rememberQueue)
            .hoverHint("重新打开时保持暂停，点击播放后从上次的位置继续。直播电台从当前直播收听。")
        }
        Section("播放诊断") { PlaybackLog() }
        ContinuitySettings()
        SourceSettings()
      }
    case .sound: SoundPane()
    case .downloads: DownloadSettings(store: library.downloads)
    case .library: LibraryTools()
    case .network: NetworkPane()
    case .updates: UpdatePane()
    }
  }
}

@MainActor struct NetworkPane: View {
  @Environment(Library.self) private var library
  @Environment(Player.self) private var player
  private let network = AppNetwork.shared
  @State private var draft = NetworkDraft(AppNetwork.shared.route)
  @State private var systemInfo = ""
  @State private var task: Task<Void, Never>?
  @State private var result = ""
  @State private var failed = false
  @State private var checking = false
  @Environment(\.scenePhase) private var phase

  private var selected: NetworkRoute? { try? draft.value(previous: network.route) }
  private var testSong: Song? {
    if let current = player.current, current.needsSource { return current }
    return library.data.lists.lazy.flatMap(\.songs).first { $0.needsSource }
  }

  var body: some View {
    VStack(spacing: 0) {
      Form {
        Section("网络连接") {
          Picker("代理方式", selection: $draft.mode) {
            Text("跟随系统").tag(NetworkRoute.Mode.system)
            Text("直连").tag(NetworkRoute.Mode.direct)
            Text("HTTP 代理").tag(NetworkRoute.Mode.manual)
          }.pickerStyle(.segmented)
          switch draft.mode {
          case .manual:
            TextField("服务器", text: $draft.host, prompt: Text("127.0.0.1"))
            TextField("端口", text: $draft.port, prompt: Text("7890"))
            if selected == nil {
              Text(validationMessage).foregroundStyle(.red).font(.callout)
            }
          case .system:
            Text(systemInfo).font(.callout).foregroundStyle(.secondary)
          case .direct:
            Text("Miyuvo 将跳过系统代理。VPN 和系统网络规则仍可能影响连接。")
              .font(.callout).foregroundStyle(.secondary)
          }
        }
        Section("连接测试") {
          HStack {
            Text("Audius 曲库")
            Spacer()
            Button("测试连接") { check(source: nil, song: nil) }
              .disabled(selected == nil || checking)
          }
          if let source = library.active, let song = testSong {
            HStack {
              VStack(alignment: .leading, spacing: 4) {
                Text(source.name)
                Text("将向音源发送《\(song.name)》的曲目信息，仅检查播放地址。")
                  .font(.callout).lineLimit(2).foregroundStyle(.secondary)
              }
              Spacer()
              Button("测试音源") { check(source: source, song: song) }
                .disabled(selected == nil || checking)
            }
          }
          if checking {
            HStack {
              ProgressView().controlSize(.small)
              Text("正在测试…").foregroundStyle(.secondary)
              Spacer()
              Button("取消") { clear() }
            }
          } else if !result.isEmpty {
            Label(result, systemImage: failed ? "exclamationmark.circle" : "checkmark.circle")
              .foregroundStyle(failed ? Color.orange : Color.secondary)
              .font(.callout).fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      Divider()
      HStack {
        Text("可先测试再应用。更改仅影响 Miyuvo 的新请求和下次播放。")
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer()
        Button("还原") { draft = NetworkDraft(network.route) }
          .disabled(draft == NetworkDraft(network.route))
        Button("应用") {
          guard let value = selected else { return }
          network.apply(value)
          draft = NetworkDraft(value)
        }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
          .disabled(selected == nil || selected == network.route)
      }.padding(.horizontal, 20).padding(.vertical, 14)
    }
    .onAppear { systemInfo = AppNetwork.systemInfo() }
    .onChange(of: phase) { _, state in
      if state == .active { systemInfo = AppNetwork.systemInfo() }
    }
    .onChange(of: draft) { _, _ in clear() }
    .onChange(of: library.activeID) { _, _ in clear() }
    .onChange(of: library.matchCatalogs) { _, _ in clear() }
    .onChange(of: library.quality) { _, _ in clear() }
    .onChange(of: testSong?.id) { _, _ in clear() }
    .onDisappear { clear() }
  }

  private var validationMessage: String {
    do {
      _ = try draft.value(previous: network.route)
      return ""
    } catch { return error.localizedDescription }
  }
  private func clear() {
    task?.cancel()
    task = nil
    result = ""
    checking = false
  }
  private func check(source: Script?, song: Song?) {
    clear()
    guard let route = selected else { return }
    checking = true
    task = Task {
      do {
        if let source, let song {
          let stream = try await Resolution(
            source: source, song: song, quality: library.quality, network: route,
            matchCatalogs: library.matchCatalogs
          ).stream()
          try Task.checkCancellation()
          library.report(source.name, "测试取址", "成功")
          library.sourceStatus[source.id] = "测试取址成功"
          library.capabilities[source.id] = stream.support
          result = stream.route + " 已取得地址，未播放音频。"
        } else {
          let ms = try await AppNetwork.probe(route)
          try Task.checkCancellation()
          library.report("Audius", "网络", "连接成功 · \(ms) ms")
          result = "Audius 可用 · \(ms) 毫秒。自定义音源需单独测试。"
        }
        failed = false
      } catch {
        guard !Task.isCancelled else { return }
        library.report(source?.name ?? "Audius", source == nil ? "网络" : "测试取址", "失败")
        if let source { library.sourceStatus[source.id] = "测试取址失败" }
        failed = true
        if error is Problem {
          result = error.localizedDescription
        } else if source != nil {
          result = "音源测试失败。" + error.localizedDescription
        } else {
          result =
            route.mode == .manual
            ? "无法通过 \(route.host):\(route.port) 访问曲库，请检查代理服务和端口。"
            : "曲库连接失败。" + error.localizedDescription
        }
      }
      checking = false
    }
  }
}
