import Foundation
import Network

/// A request-scoped copy is also passed to the isolated LX process over stdin.
public struct NetworkRoute: Codable, Equatable, Sendable {
  public enum Mode: String, Codable, Sendable { case system, direct, manual }
  public var mode: Mode
  public var host: String
  public var port: Int

  public init(mode: Mode = .system, host: String = "127.0.0.1", port: Int = 7890) {
    self.mode = mode
    self.host = host
    self.port = port
  }

  public static func validHost(_ name: String) -> Bool {
    if IPv4Address(name) != nil || IPv6Address(name) != nil { return true }
    guard !name.isEmpty, name.utf8.count <= 253,
      name.contains(where: { $0.isLetter || $0 == "-" })
    else { return false }
    return name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { part in
      !part.isEmpty && part.utf8.count <= 63 && part.first != "-" && part.last != "-"
        && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }
  }

  public var valid: Bool { Self.validHost(host) && (1...65535).contains(port) }

  public func configure(_ configuration: URLSessionConfiguration) {
    switch mode {
    case .system:
      configuration.connectionProxyDictionary = nil
    case .direct:
      configuration.connectionProxyDictionary = [
        "HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0,
        "ProxyAutoConfigEnable": 0, "ProxyAutoDiscoveryEnable": 0,
      ]
    case .manual:
      configuration.connectionProxyDictionary = [
        "HTTPEnable": 1, "HTTPProxy": host, "HTTPPort": port,
        "HTTPSEnable": 1, "HTTPSProxy": host, "HTTPSPort": port,
        "SOCKSEnable": 0, "ProxyAutoConfigEnable": 0, "ProxyAutoDiscoveryEnable": 0,
      ]
    }
  }

  public func configuration() -> URLSessionConfiguration {
    let config = URLSessionConfiguration.ephemeral
    configure(config)
    return config
  }
}
