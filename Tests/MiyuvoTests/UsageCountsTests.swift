import XCTest
@testable import Miyuvo

final class UsageCountsTests: XCTestCase {
  @MainActor func testConsentOfflineUTCAndMilestones() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let network = AppNetwork(defaults: defaults)
    var requests = [URLRequest]()
    func make() -> UsageCounts {
      UsageCounts(defaults: defaults, network: network) { requests.append($0) }
    }
    var usage = make()
    func day(_ n: Int) -> Date { Date(timeIntervalSince1970: Double(20000 + n) * 86400) }
    XCTAssertTrue(Setting.results("隐私").contains(.usageCounts))
    XCTAssertFalse(usage.enabled)
    usage.recordActivation(now: day(-2))
    network.offline = true
    usage.setEnabled(true)
    usage.use(.play, success: true)
    XCTAssertTrue(requests.isEmpty)
    network.offline = false
    usage.recordActivation(now: day(1).addingTimeInterval(-1))
    let first = try XCTUnwrap(requests.first)
    XCTAssertTrue(first.url!.absoluteString.hasPrefix(
      "https://products-insights.pages.dev/count/4c227097-5e6d-4c15-a838-770ae386de9d/v2-day-first-3-"))
    XCTAssertEqual(first.httpMethod, "POST")
    XCTAssertNil(first.httpBody)
    XCTAssertFalse(first.httpShouldHandleCookies)
    XCTAssertEqual(first.allHTTPHeaderFields, ["User-Agent": "Miyuvo"])
    usage.setEnabled(false)
    usage.recordActivation(now: day(1))
    usage.setEnabled(true, now: day(0))
    usage = make()
    XCTAssertTrue(usage.enabled)
    usage.recordActivation(now: day(0))
    XCTAssertEqual(requests.count, 1)
    for (offset, event) in [(1,"return1"),(3,"return3"),(7,"return7"),(8,"active"),(14,"return14"),(30,"return30"),(31,"active")] {
      usage.recordActivation(now: day(offset))
      XCTAssertTrue(requests.last!.url!.lastPathComponent.hasPrefix("v2-day-" + event + "-"))
      usage.recordActivation(now: day(offset).addingTimeInterval(3600))
    }
    usage.recordActivation(now: day(29))
    XCTAssertEqual(requests.count, 8)
  }

  @MainActor func testPreviousChoiceAndDiagnostics() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var events = [String]()
    let app = Insights(defaults: defaults, product: "Test", productID: "test", firstKey: "first",
      online: { true }, configuration: { .ephemeral }) { events.append($0.url!.lastPathComponent) }
    XCTAssertTrue(app.needsConsent)
    defaults.set(false, forKey: "usageCounts.enabled")
    XCTAssertFalse(app.needsConsent)
    defaults.set(true, forKey: "usageCounts.enabled")
    XCTAssertTrue(app.needsConsent)
    XCTAssertFalse(app.enabled)
    let day = Date(timeIntervalSince1970: 1735689600)
    app.setEnabled(true, now: day)
    XCTAssertFalse(app.needsConsent)
    app.use("play", success: false, core: true, now: day)
    app.use("play", success: true, core: true, now: day)
    app.use("play", success: true, core: true, now: day)
    XCTAssertEqual(Array(events.suffix(3)), ["v2-use-play-fail-day","v2-use-play-ok-success","v2-use-play-ok-repeat"])
    app.diagnose(begin: day.addingTimeInterval(-60), end: day, crashes: 5, hangs: 3)
    for _ in 1...2 { app.diagnose(begin: day, end: day.addingTimeInterval(3600), crashes: 1, hangs: 1) }
    XCTAssertEqual(Array(events.suffix(2)), ["v2-crash","v2-hang"])
    app.setEnabled(false, now: day)
    app.use("play", success: true, core: true, now: day)
    XCTAssertEqual(events.count, 6)
    XCTAssertFalse(app.needsConsent)
  }
}
