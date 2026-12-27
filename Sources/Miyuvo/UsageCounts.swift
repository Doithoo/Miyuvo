import Foundation
import Observation

/// One opt-in activation per UTC day. The two day numbers never leave this Mac.
@MainActor @Observable final class UsageCounts {
  static let shared = UsageCounts(defaults: .standard, network: .shared)
  private let defaults: UserDefaults
  private let network: AppNetwork
  private let consentKey = "usageCounts.enabled"
  private let firstKey = "usageCounts.firstDay"
  private let lastKey = "usageCounts.lastDay"
  private(set) var enabled: Bool
  @ObservationIgnored private var session: URLSession?

  init(defaults: UserDefaults, network: AppNetwork) {
    self.defaults = defaults
    self.network = network
    enabled = defaults.bool(forKey: consentKey)
  }

  func setEnabled(_ value: Bool) {
    enabled = value
    defaults.set(value, forKey: consentKey)
    recordActivation()
  }

  func recordActivation() {
    guard enabled, !network.offline else {
      session?.invalidateAndCancel()
      session = nil
      return
    }
    #if DEBUG
      if ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] != nil { return }
    #endif
    guard let request = nextRequest(now: Date()) else { return }
    let config = network.route.configuration()
    config.httpCookieStorage = nil
    config.httpShouldSetCookies = false
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForResource = 8
    let client = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    session = client
    client.dataTask(with: request) { _, _, _ in
      client.finishTasksAndInvalidate()
    }.resume()
  }

  // Reserve the day before starting a non-idempotent POST. An interrupted response
  // cannot tell us whether the counter already advanced. Never replay missed days.
  func nextRequest(now: Date) -> URLRequest? {
    guard enabled, !network.offline else { return nil }
    let day = Int(floor(now.timeIntervalSince1970 / 86400))
    if let last = defaults.object(forKey: lastKey) as? Int, last >= day { return nil }
    let start = defaults.object(forKey: firstKey) as? Int ?? day
    let event: String
    switch day - start {
    case 0: event = "first"
    case 7: event = "return7"
    case 30: event = "return30"
    default: event = "active"
    }
    let base = "https://products-insights.pages.dev/count/4c227097-5e6d-4c15-a838-770ae386de9d/"
    var request = URLRequest(url: URL(string: base + event)!, timeoutInterval: 5)
    request.httpMethod = "POST"
    request.httpShouldHandleCookies = false
    request.setValue("Miyuvo", forHTTPHeaderField: "User-Agent")
    defaults.set(start, forKey: firstKey)
    defaults.set(day, forKey: lastKey)
    return request
  }

  private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping (URLRequest?) -> Void
    ) {
      completionHandler(nil)
    }
  }
}
