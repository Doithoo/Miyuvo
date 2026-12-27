import MiyuvoNetwork
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
  case general, playback, sound, lyrics, downloads, keys, library, sync, network, updates
  var id: Self { self }
  var item: (String, String) {
    switch self {
    case .general: ("通用", "gearshape")
    case .playback: ("播放", "play.circle")
    case .lyrics: ("歌词", Design.lyricsSymbol)
    case .sound: ("音效", "slider.horizontal.3")
    case .downloads: ("下载", "tray.and.arrow.down")
    case .library: ("资料库", "books.vertical")
    case .keys: ("快捷键", "keyboard")
    case .sync: ("设备同步", "arrow.triangle.2.circlepath.icloud")
    case .network: ("网络", "network")
    case .updates: ("更新", "arrow.triangle.2.circlepath")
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
  @AppStorage("showAlbums") private var albums = false
  @AppStorage("settingsTab") private var tab = SettingsTab.general

  @AppStorage("searchOnLaunch") private var searchOnLaunch = false
  @AppStorage("clearSearch") private var clearSearch = false
  @State private var keyword = ""
  @State private var destination: Setting?
  @State private var draft = NetworkDraft(AppNetwork.shared.route)
  private var dirty: Bool { draft != NetworkDraft(AppNetwork.shared.route) }
  private func reveal(_ item: Setting) {
    library.searchFocus.dismiss()
    tab = item.tab
    keyword = ""
    destination = item
  }
  var body: some View {
    let searching = !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    let matches = searching ? Setting.results(keyword) : []
    let current: SettingsTab? = searching ? matches.first?.tab : tab
    #if DEBUG
      let preview =
        ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] == nil
        ? nil
        : ProcessInfo.processInfo.environment["MIYUVO_PAGE"].flatMap {
          SettingsTab(rawValue: String($0.dropFirst(4)))
        }
      let selected = preview ?? current
    #else
      let selected = current
    #endif
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 8) {
        SearchBox(role: .settings, text: $keyword, width: 150)
        ScrollView {
          VStack(spacing: 3) {
            if searching {
              ForEach(matches, id: \.self) { item in
                Button {
                  reveal(item)
                } label: {
                  VStack(alignment: .leading, spacing: 3) {
                    Text(item.tab.item.0 + " ›").font(.caption).foregroundStyle(.secondary)
                    Text(item.title).font(.system(size: 13)).lineLimit(2)
                  }.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6).padding(.horizontal, 8)
                }.buttonStyle(ControlButtonStyle(shape: RoundedRectangle(cornerRadius: 7)))
                  .accessibilityLabel(item.tab.item.0 + " › " + item.title)
              }
            } else {
              ForEach(SettingsTab.allCases) { value in
                Button {
                  destination = nil
                  tab = value
                  keyword = ""
                } label: {
                  SidebarRowLabel(
                    location: .settings, icon: value.item.1, title: value.item.0,
                    selected: selected == value)
                }.buttonStyle(.plain).accessibilityAddTraits(selected == value ? .isSelected : [])
              }
            }
          }.id(keyword)
        }
      }.padding(14).frame(width: 178).background(.thinMaterial)
      Divider()
      if let selected {
        VStack(alignment: .leading, spacing: 0) {
          Text(selected.item.0).font(.title2.bold()).padding(.leading, 21).padding(.top, 14)
          ScrollViewReader { proxy in
            pane(selected).id(selected)
              .environment(\.settingSpotlight, destination)
              .task(id: destination) {
                guard let target = destination, selected == target.tab else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                proxy.scrollTo(target, anchor: .center)
                try? await Task.sleep(for: .milliseconds(1800))
                if !Task.isCancelled && destination == target { destination = nil }
              }
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      } else {
        ContentUnavailableView {
          Label("未找到相关设置", systemImage: "magnifyingglass")
        } actions: {
          Button("清空搜索") { keyword = "" }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }.formStyle(.grouped).toggleStyle(.switch)
      .frame(width: 726, height: 586).preferredColorScheme(appearance.scheme)
      .onChange(of: keyword) { if !keyword.isEmpty { destination = nil } }
      .onChange(of: library.guide.setting, initial: true) { _, item in
        guard let item else { return }
        library.guide.setting = nil
        reveal(item)
      }
      .background {
        if dirty {
          DraftCloseGuard { draft = NetworkDraft(AppNetwork.shared.route) }.frame(
            width: 0, height: 0)
        }
      }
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
          }.pickerStyle(.segmented).setting(.appearance)
          Picker("本地音乐", selection: $albums) {
            Text("歌曲列表").tag(false)
            Text("专辑封面").tag(true)
          }.setting(.local)
          Toggle("播放时显示音乐律动", isOn: $player.showPulse).setting(.pulse)
          PulseStylePicker().setting(.style)
          Toggle("显示唱臂", isOn: $player.showTonearm)
            .disabled(player.usesWater)
            .hoverHint("适用于光柱、琴弦和极简样式")
            .setting(.tonearm)
        }
        Section("侧边栏与主页") {
          HomeSettings().setting(.home)
          Toggle("艺人", isOn: $showArtists).setting(.artists)
          Toggle("专辑", isOn: $showRecords).setting(.albums)
        }
        Section("快捷控制") {
          Toggle("在菜单栏显示播放器", isOn: $showStatusPlayer).setting(.menu)
          Picker("点击主窗口关闭按钮时", selection: $closeAction) {
            Text("每次询问").tag(MainCloseAction.ask)
            Text("在后台继续播放").tag(MainCloseAction.background)
            Text("退出 Miyuvo").tag(MainCloseAction.quit)
          }.setting(.close)
          if !showStatusPlayer && closeAction != .quit {
            Text("选择在后台运行时，会暂时显示菜单栏播放器，直到重新打开主窗口。")
              .font(.callout).foregroundStyle(.secondary)
          }
        }
        Section("搜索与浏览") {
          Toggle(
            "离线播放",
            isOn: Binding(
              get: { AppNetwork.shared.offline }, set: { AppNetwork.shared.offline = $0 })
          ).setting(.offline)
          Picker("搜索范围", selection: $library.provider) {
            ForEach(Provider.allCases) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.menu).setting(.scope)
          Picker("浏览平台", selection: $library.browseSource) {
            ForEach(ShelfSource.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.menu).setting(.browse)
          Text("浏览平台用于主页、歌单广场和排行榜。选择综合搜索时，关键词将发送至五个在线平台。")
            .font(.callout).foregroundStyle(.secondary)

          Toggle("启动后聚焦搜索框", isOn: $searchOnLaunch).setting(.focus)
          Toggle("提交搜索后清空输入框", isOn: $clearSearch).setting(.clear)
          Toggle("在本机保留最近 \(Library.searchHistoryLimit) 条搜索历史", isOn: $library.rememberSearch)
            .hoverHint("只保存已提交的搜索，关闭后清空历史。").setting(.history)
          if !library.history.isEmpty { Button("清空搜索历史") { library.clearSearchHistory() } }
        }
        Section("隐私") {
          Toggle(
            Setting.usageCounts.title,
            isOn: Binding(
              get: { UsageCounts.shared.enabled },
              set: { UsageCounts.shared.setEnabled($0) })
          ).setting(.usageCounts)
          Text("默认关闭。开启后，每个 UTC 日最多向开发者发送一次首次参与、活跃或第 7、30 天回访计数。不会发送设备标识、曲目或搜索记录。离线播放时暂停，可随时关闭。")
            .font(.callout).foregroundStyle(.secondary)
        }
        Section {
          LabeledContent(
            "Miyuvo · 觅悠",
            value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
          ).setting(.about)
          HStack(spacing: 18) {
            ForEach(ProjectLink.allCases, id: \.self) { link in
              Link(link.title, destination: link.url)
                .hoverHint("在浏览器中打开" + link.title)
            }
          }.setting(.projectLinks)
        }
      }
    case .playback:

      Form {
        Section("播放控制") {
          LabeledContent("音量") {
            Slider(value: $player.volume, in: 0...1).frame(width: 175).accessibilityLabel("音量")
            Text(player.volume, format: .percent.precision(.fractionLength(0)))
              .monospacedDigit().frame(width: 44, alignment: .trailing)
          }.setting(.volume)
          Picker("循环模式", selection: $player.loop) {
            ForEach([LoopMode.off, .all, .one], id: \.self) { Text($0.label) }
          }.setting(.loop)
          Toggle("随机播放", isOn: $player.shuffle).setting(.shuffle)
          Toggle("提前缓冲下一首", isOn: $player.prepareOnline).setting(.buffer)
          Text("曲末约 10 秒将下一首信息发送给当前音源，预读音频会消耗流量。交叉渐变仅在音频就绪时生效。").font(.callout).foregroundStyle(
            .secondary)
          Toggle("退出时记住播放队列和进度", isOn: $player.rememberQueue)
            .hoverHint("重新打开时保持暂停，点击播放后从上次的位置继续。直播电台从当前直播收听。").setting(.queue)
        }
        Section("播放诊断") { PlaybackLog().setting(.log) }
        ContinuitySettings()
        SourceSettings()
      }
    case .sound: SoundPane()
    case .downloads: DownloadSettings(store: library.downloads)
    case .library: LibraryTools()
    case .network: NetworkPane(draft: $draft)
    case .updates: UpdatePane()
    }
  }
}

@MainActor struct NetworkPane: View {
  @Environment(Library.self) private var library
  @Environment(Player.self) private var player
  private let network = AppNetwork.shared
  @Binding var draft: NetworkDraft
  @State private var systemInfo = ""
  @State private var task: Task<Void, Never>?
  @State private var result = ""
  @State private var failed = false
  @State private var checking = false
  @Environment(\.scenePhase) private var phase

  private var dirty: Bool { draft != NetworkDraft(network.route) }
  private var selected: NetworkRoute? { try? draft.value(previous: network.route) }
  private var testSong: Song? {
    library.verificationSong(player.current)
  }

  var body: some View {
    VStack(spacing: 0) {
      Form {
        Section("网络连接") {
          Picker("代理方式", selection: $draft.mode) {
            Text("跟随系统").tag(NetworkRoute.Mode.system)
            Text("直连").tag(NetworkRoute.Mode.direct)
            Text("HTTP 代理").tag(NetworkRoute.Mode.manual)
          }.pickerStyle(.segmented).setting(.proxy)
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
          }.setting(.test)
          if let source = library.active {
            HStack {
              VStack(alignment: .leading, spacing: 4) {
                Text(source.name)
                Text(testSong.map { "将向音源发送《\($0.name)》的曲目信息，仅检查播放地址。" } ?? "运行脚本检查初始化，可能联网，不发送曲目信息。")
                  .font(.callout).lineLimit(2).foregroundStyle(.secondary)
              }
              Spacer()
              Button(testSong == nil ? "检查初始化" : "测试音源") { check(source: source, song: testSong) }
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
            Label(
              (selected == network.route ? "当前配置 · " : "草稿测试 · ") + result,
              systemImage: failed ? "exclamationmark.circle" : "checkmark.circle"
            )
            .foregroundStyle(failed ? Color.orange : Color.secondary)
            .font(.callout).fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      Divider()
      HStack {
        if dirty {
          Label("尚未应用", systemImage: "circle.dotted").font(.callout).foregroundStyle(.secondary)
        }
        Text(dirty ? "测试使用草稿，应用后对新请求生效。" : "可先测试再应用。更改仅影响 Miyuvo 的新请求和下次播放。")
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
    .onChange(of: network.route) { clear() }
    .onChange(of: library.active) { _, _ in clear() }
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
        if let source {
          result = try await library.verifySource(source, song: song, route: route)
        } else {
          let ms = try await AppNetwork.probe(route)
          try Task.checkCancellation()
          library.report("Audius", "网络", "连接成功 · \(ms) ms")
          result = "Audius 可用 · \(ms) 毫秒。自定义音源需单独测试。"
        }
        failed = false
      } catch {
        guard !Task.isCancelled else { return }
        if source == nil { library.report("Audius", "网络", "失败") }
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
