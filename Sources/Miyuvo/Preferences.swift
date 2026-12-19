import MiyuvoNetwork
import SwiftUI

enum SettingsTab: String { case general, playback, sound, downloads, network, updates }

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
  @AppStorage("showAlbums") private var albums = false
  @AppStorage("settingsTab") private var tab = SettingsTab.network

  var body: some View {
    @Bindable var library = library
    @Bindable var player = player
    TabView(selection: $tab) {
      Form {
        Section("显示") {
          Picker("外观", selection: $appearance) {
            ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue) }
          }.pickerStyle(.segmented)
          Picker("本地音乐", selection: $albums) {
            Text("歌曲列表").tag(false)
            Text("专辑封面").tag(true)
          }
        }
        Section("快捷控制") {
          Toggle("在菜单栏显示播放器", isOn: $showStatusPlayer)
          Toggle(
            "全局快捷键",
            isOn: Binding(get: { player.shortcuts.enabled }, set: { player.enableKeys($0) }))
          Text(player.shortcuts.issue ?? "⌃⌥空格 播放或暂停     ⌃⌥← 上一首     ⌃⌥→ 下一首").font(.callout)
            .foregroundStyle(.secondary)
        }
        Section("搜索") {
          Picker("搜索曲库", selection: $library.provider) {
            ForEach(Provider.allCases) { Text($0.rawValue).tag($0) }
          }
          Text("与主窗口的曲库选择同步，下次打开时保留。")
            .font(.callout).foregroundStyle(.secondary)
        }
        Section {
          LabeledContent(
            "Miyuvo · 觅悠",
            value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
        }
      }.tabItem { Label("通用", systemImage: "gearshape") }.tag(SettingsTab.general)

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
          Toggle("退出时记住播放队列和进度", isOn: $player.rememberQueue)
            .help("重新打开时保持暂停，点击播放后从上次的位置继续。直播电台从当前直播收听。")
        }
        ContinuitySettings()
        Section("LX Music") {
          LinkImportButton()
          Picker("自定义音源", selection: $library.activeID) {
            Text("停用").tag("")
            ForEach(library.scripts) { Text($0.name).tag($0.id) }
          }
          Picker("首选音质", selection: $library.quality) {
            ForEach(["128k", "320k", "flac", "flac24bit"], id: \.self) { Text($0) }
          }
          Toggle("原平台失败时匹配其他曲库的同一版本", isOn: $library.matchCatalogs)
          Toggle("优先使用 LX 本机音频和同步歌词", isOn: $library.useLXCache)
          Text("仅使用选中的音源。匹配时会将歌名和艺人发给酷我或网易云。")
            .font(.callout).foregroundStyle(.secondary)
        }
      }.tabItem { Label("播放", systemImage: "play.circle") }.tag(SettingsTab.playback)

      SoundPane().tabItem { Label("音效", systemImage: "slider.horizontal.3") }.tag(SettingsTab.sound)
      DownloadSettings(store: library.downloads).tabItem {
        Label("下载", systemImage: "arrow.down.circle")
      }.tag(SettingsTab.downloads)
      NetworkPane().tabItem { Label("网络", systemImage: "network") }.tag(SettingsTab.network)
      UpdatePane().tabItem { Label("更新", systemImage: "arrow.triangle.2.circlepath") }.tag(
        SettingsTab.updates)
    }
    .formStyle(.grouped).toggleStyle(.switch).tint(.miyuvo)
    .frame(width: 550, height: 470)
    .preferredColorScheme(appearance.scheme)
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
              .foregroundStyle(failed ? Color.orange : Color.miyuvo)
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
          result = stream.route + " 已取得地址，未播放音频。"
        } else {
          let ms = try await AppNetwork.probe(route)
          try Task.checkCancellation()
          result = "Audius 可用 · \(ms) 毫秒。自定义音源需单独测试。"
        }
        failed = false
      } catch {
        guard !Task.isCancelled else { return }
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
