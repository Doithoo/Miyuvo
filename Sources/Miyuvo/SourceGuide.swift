import MiyuvoNetwork
import SwiftUI

extension Library {
  func verificationSong(_ requested: Song?) -> Song? {
    if let requested, requested.needsSource { return requested }
    return data.lists.lazy.flatMap(\.songs).first(where: \.needsSource)
  }

  // Use the same diagnostic path as Network settings. Never start the player,
  // touch the queue, or record a successful play during verification.
  func verifySource(_ source: Script, song: Song?, route: NetworkRoute) async throws -> String {
    guard active == source else { throw Problem("音源已更改，请重新选择。") }
    let stage = song == nil ? "测试初始化" : "测试取址"
    let support: String
    let detail: String
    do {
      if let song {
        let stream = try await Resolution(
          source: source, song: song, quality: quality,
          network: route, matchCatalogs: matchCatalogs
        ).stream()
        support = stream.support
        detail = stream.route + " 已取得地址，未播放音频。"
      } else {
        let platforms = try await Resolution.initialize(source, route: route)
        support = Resolution.Stream.supportDescription(platforms)
        detail = "脚本已初始化" + support + "。尚未验证具体歌曲的播放地址。"
      }
    } catch {
      guard !Task.isCancelled, active == source else { throw CancellationError() }
      report(source.name, stage, "失败")
      sourceStatus[source.id] = stage + "失败"
      throw error
    }
    try Task.checkCancellation()
    guard active == source else { throw Problem("音源已更改，请重新测试。") }
    report(source.name, stage, "成功")
    sourceStatus[source.id] = stage + "成功"
    capabilities[source.id] = support
    return detail
  }
}

struct SourceGuide: View {
  private enum Step: Int, CaseIterable {
    case add, choose, test, finish
    var name: String {
      switch self {
      case .add: "导入"
      case .choose: "启用"
      case .test: "测试"
      case .finish: "完成"
      }
    }
  }
  @Environment(Library.self) private var library
  @Environment(Player.self) private var player
  @State private var step = Step.add
  @State private var selected = ""
  @State private var checking = false
  @State private var message = ""
  @State private var failed = false
  @State private var testSong: Song?
  private var guide: Guide { library.guide }
  private var choice: Script? { library.scripts.first { $0.id == selected } }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("配置播放音源").font(.title2.bold())
        Spacer()
        ForEach(Step.allCases, id: \.self) { item in
          if item != .add {
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
          }
          Text(item.name).font(.callout.weight(item == step ? .semibold : .regular))
            .foregroundStyle(item == step ? Color.primary : .secondary)
            .accessibilityValue(item == step ? "当前步骤" : "")
        }
      }.padding(.bottom, 20)
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          switch step {
          case .add: add
          case .choose: choose
          case .test: test
          case .finish: finish
          }
          if step != .finish && !message.isEmpty {
            Label(message, systemImage: failed ? "exclamationmark.triangle" : "checkmark.circle")
              .font(.callout).foregroundStyle(failed ? Color.orange : .secondary)
              .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
          }
          if step == .test && AppNetwork.shared.offline {
            Button("恢复在线") { AppNetwork.shared.offline = false }
          } else if step == .test && failed {
            Button("打开网络设置…") { guide.close(.settings(.proxy)) }
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.id(step)
      Divider().padding(.bottom, 16)
      HStack {
        if guide.canReturn, [.add, .choose].contains(step) {
          Button("返回") { guide.back() }
        }
        Spacer()
        if !checking {
          Button(step == .finish ? "完成" : (step == .test ? "稍后测试" : "关闭")) { guide.close() }
            .keyboardShortcut(.cancelAction)
        }
        controls
      }
    }.padding(24).frame(width: 498, height: 398)
      .onAppear {
        if !library.scripts.isEmpty { chooseSource() }
      }
      .onChange(of: library.active) { old, new in
        if step == .test || step == .finish,
          new != choice || choice == nil || (old?.id == new?.id && old != new)
        {
          chooseSource()
        }
      }
      .onChange(of: library.scripts) {
        if step == .choose && choice == nil && !selected.isEmpty { chooseSource() }
      }
      .onChange(of: AppNetwork.shared.route) { invalidateTest() }
      .onChange(of: AppNetwork.shared.offline) { invalidateTest() }
      .onChange(of: library.quality) { invalidateTest() }
      .onChange(of: library.matchCatalogs) { invalidateTest() }
      .task(id: checking) {
        guard checking, let source = choice, library.active == source,
          !AppNetwork.shared.offline
        else { return }
        do {
          let detail = try await library.verifySource(
            source, song: testSong, route: AppNetwork.shared.route)
          try Task.checkCancellation()
          move(.finish)
          message = detail
        } catch {
          guard !Task.isCancelled else { return }
          checking = false
          failed = true
          message = error.localizedDescription
        }
      }
  }

  private func move(_ next: Step) {
    checking = false
    failed = false
    message = ""
    step = next
  }
  private func chooseSource() {
    selected = library.scripts.count == 1 ? library.scripts[0].id : library.active?.id ?? ""
    move(library.scripts.isEmpty ? .add : .choose)
  }
  private func invalidateTest() {
    if step == .test || step == .finish { move(.test) }
  }

  @ViewBuilder private var add: some View {
    Text("请选择你信任且有权使用的音源。新脚本导入后默认停用。")
      .foregroundStyle(.secondary)
    SourceImportActions(guided: true) { text, error in
      if !error {
        chooseSource()
        if library.scripts.count > 1 { selected = "" }
      }
      message = text
      failed = error
    }
  }

  @ViewBuilder private var choose: some View {
    Text("选择播放音源").font(.headline)
    Picker("播放音源", selection: $selected) {
      Text("请选择…").tag("")
      ForEach(library.scripts) { script in
        Text(library.sourceLabel(script) + (library.activeID == script.id ? " · 已启用" : "")).tag(
          script.id)
      }
    }.labelsHidden().accessibilityLabel("播放音源")
    if let choice {
      let host: String? = {
        if case .online(let host, _) = choice.origin { return host }
        return nil
      }()
      Text([choice.originLabel, host].compactMap { $0 }.joined(separator: " · "))
        .font(.callout).foregroundStyle(.secondary)
    }
    Text("启用后，脚本可以联网并向第三方发送曲目信息。请确认来源可信。更改会保存为主音源，备用音源可在「播放音源与导入」中管理。")
      .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private var test: some View {
    Text("已启用「\(choice?.name ?? "")」").font(.headline).lineLimit(2)
    if AppNetwork.shared.offline {
      Text("当前为离线播放。恢复在线后可测试此音源。")
    } else if let song = testSong {
      Text("测试将把《\(song.name)》的曲目信息发给该音源，只检查地址，不播放音乐。").fixedSize(horizontal: false, vertical: true)
      if library.matchCatalogs {
        Text("已开启跨库匹配，歌名和艺人可能发往酷我或网易云。")
          .font(.callout).foregroundStyle(.secondary)
      }
    } else {
      Text("暂无需要音源的曲目。可先运行脚本检查初始化和支持的平台。脚本可能联网，Miyuvo 不会发送歌曲信息。")
        .fixedSize(horizontal: false, vertical: true)
    }
    if checking {
      HStack {
        ProgressView().controlSize(.small)
        Text("正在测试…").foregroundStyle(.secondary)
      }
    }
  }

  @ViewBuilder private var finish: some View {
    VStack(spacing: 12) {
      Image(systemName: "checkmark.circle").font(.system(size: 40, weight: .light))
        .accessibilityHidden(true)
      Text(testSong == nil ? "脚本初始化成功" : "已取得播放地址").font(.title2.bold())
      Text(message).foregroundStyle(.secondary).textSelection(.enabled)
      Text(testSong == nil ? "搜索一首歌曲，双击试播。" : "只有实际起播后，才会记为播放成功。")
        .font(.callout).foregroundStyle(.secondary)
    }.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 218)
  }

  @ViewBuilder private var controls: some View {
    switch step {
    case .add:
      if !library.scripts.isEmpty { Button("使用已有音源") { chooseSource() } }
    case .choose:
      Button("导入其他音源…") { move(.add) }
      Button(choice == library.active && choice != nil ? "继续" : "信任并启用") {
        guard let source = choice else { return }
        if library.active != source { library.activeID = source.id }
        testSong = library.verificationSong(guide.requested ?? player.current)
        move(.test)
      }.disabled(choice == nil)
    case .test:
      if checking {
        Button("取消测试") { move(.test) }.keyboardShortcut(.cancelAction)
      } else {
        Button("重新选择") { chooseSource() }
        Button(testSong == nil ? "检查初始化" : "测试取址") {
          move(.test)
          checking = true
        }.disabled(AppNetwork.shared.offline || choice == nil || choice != library.active)
      }
    case .finish:
      if guide.resumeRequested, let song = guide.requested, player.current == song, !player.playing,
        !player.waiting
      {
        Button("返回并播放") { guide.close(.retry(song)) }.buttonStyle(.borderedProminent)
      } else if testSong == nil {
        Button("搜索音乐") { guide.close(.search) }.buttonStyle(.borderedProminent)
      } else {
        Button("重新测试") { move(.test) }
      }
    }
  }
}
