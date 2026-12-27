import Foundation
import Observation

@MainActor @Observable final class UsageCounts {
  static let shared = UsageCounts(defaults: .standard, network: .shared)
  private let insights: Insights
  private(set) var enabled: Bool
  enum Action: String { case play, lyrics, desktop, immersive, eq, update, `import` }
  static let explanation = "默认关闭。开启后向开发者分享活跃、回访、应用版本、macOS 大版本、功能使用、起播、导入和更新结果，以及崩溃和卡顿次数。不发送设备标识、曲目、路径、搜索词或日志。离线播放时暂停，随时可在「设置 → 通用 → 隐私」关闭。"

  init(defaults: UserDefaults, network: AppNetwork, send: ((URLRequest) -> Void)? = nil) {
    let snapshot = ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] != nil
    insights = Insights(defaults: defaults, product: "Miyuvo",
      productID: "4c227097-5e6d-4c15-a838-770ae386de9d", firstKey: "usageCounts.firstDay",
      online: { !network.offline && !snapshot },
      configuration: { network.route.configuration() }, receive: send)
    enabled = insights.enabled
  }

  func ask() {
    guard ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] == nil else { return }
    insights.ask(title: "是否参与匿名使用统计？", message: Self.explanation,
                 decline: "暂不参与", accept: "同意参与") { self.setEnabled($0) }
  }

  func setEnabled(_ value: Bool, now: Date = Date()) {
    enabled = value
    insights.setEnabled(value, now: now)
  }

  func recordActivation(now: Date = Date()) { insights.activate(now: now) }

  func use(_ action: Action, success: Bool? = nil) {
    insights.use(action.rawValue, success: success, core: action == .play)
  }
}
