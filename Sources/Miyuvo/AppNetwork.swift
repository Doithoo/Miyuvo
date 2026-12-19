import Foundation
import MiyuvoNetwork
import Observation

@MainActor @Observable final class AppNetwork {
  static let shared = AppNetwork()
  private static let key = "networkRoute"
  private let defaults: UserDefaults
  var offline: Bool { didSet { defaults.set(offline, forKey: "offlinePlayback") } }
  private(set) var route: NetworkRoute
  private(set) var session: URLSession

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    offline = defaults.bool(forKey: "offlinePlayback")
    let saved = defaults.data(forKey: Self.key).flatMap {
      try? JSONDecoder().decode(NetworkRoute.self, from: $0)
    }
    let initial = saved.flatMap { $0.valid ? $0 : nil } ?? NetworkRoute()
    route = initial
    session = URLSession(configuration: initial.configuration())
  }

  func apply(_ value: NetworkRoute) {
    guard value.valid, route != value, let data = try? JSONEncoder().encode(value) else { return }
    defaults.set(data, forKey: Self.key)
    let previous = session
    session = URLSession(configuration: value.configuration())
    route = value
    previous.finishTasksAndInvalidate()
  }

  static func systemInfo() -> String {
    let prefs = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? Fields ?? [:]
    var labels = [String]()
    for key in ["HTTP", "HTTPS", "SOCKS"] where prefs.str(key + "Enable") == "1" {
      let host = prefs.str(key + "Proxy")
      let port = prefs.str(key + "Port")
      if !host.isEmpty, !port.isEmpty { labels.append("\(key)  \(host):\(port)") }
    }
    if prefs.str("ProxyAutoConfigEnable") == "1" || prefs.str("ProxyAutoDiscoveryEnable") == "1" {
      labels.append("自动代理")
    }
    return labels.isEmpty ? "系统未启用代理" : labels.joined(separator: "   ·   ")
  }

  nonisolated static func probe(_ route: NetworkRoute) async throws -> Int {
    let session = URLSession(configuration: route.configuration())
    defer { session.invalidateAndCancel() }
    let start = Date()
    let request = URLRequest(
      url: URL(string: "https://api.audius.co/v1/tracks/trending?limit=1&app_name=Miyuvo")!,
      cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw Problem("未收到有效的 HTTP 响应。") }
    guard http.statusCode == 200 else { throw Problem("Audius 返回 HTTP \(http.statusCode)。") }
    guard let json = try? JSONSerialization.jsonObject(with: data) as? Fields,
      json["data"] is [Fields]
    else { throw Problem("返回内容不是预期的曲库数据。") }
    return Int(Date().timeIntervalSince(start) * 1000)
  }
}

struct NetworkDraft: Equatable {
  var mode: NetworkRoute.Mode
  var host: String
  var port: String

  init(_ route: NetworkRoute) {
    mode = route.mode
    host = route.host
    port = String(route.port)
  }

  func value(previous: NetworkRoute) throws -> NetworkRoute {
    var result = previous
    result.mode = mode
    if mode == .manual {
      let name = host.trimmingCharacters(in: .whitespacesAndNewlines)
      let number = port.trimmingCharacters(in: .whitespacesAndNewlines)
      guard NetworkRoute.validHost(name) else {
        throw Problem("请输入 IP 地址或主机名，无需协议、端口或路径。")
      }
      guard number.allSatisfy(\.isNumber), let value = Int(number), (1...65535).contains(value)
      else { throw Problem("端口应为 1 到 65535 之间的整数。") }
      result.host = name
      result.port = value
    }
    return result
  }
}
