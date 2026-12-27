import XCTest

@testable import Miyuvo

final class UsageCountsTests: XCTestCase {
  @MainActor func testConsentOfflineUTCAndMilestones() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let network = AppNetwork(defaults: defaults)
    var usage = UsageCounts(defaults: defaults, network: network)
    func day(_ n: Int) -> Date { Date(timeIntervalSince1970: Double(20000 + n) * 86400) }
    XCTAssertTrue(Setting.results("隐私").contains(.usageCounts))
    XCTAssertFalse(usage.enabled)
    XCTAssertNil(usage.nextRequest(now: day(-2)))
    network.offline = true
    usage.setEnabled(true)
    XCTAssertNil(usage.nextRequest(now: day(-1)))
    network.offline = false
    let first = try XCTUnwrap(usage.nextRequest(now: day(1).addingTimeInterval(-1)))
    XCTAssertEqual(
      first.url?.absoluteString,
      "https://products-insights.pages.dev/count/4c227097-5e6d-4c15-a838-770ae386de9d/first")
    XCTAssertEqual(first.httpMethod, "POST")
    XCTAssertNil(first.httpBody)
    XCTAssertFalse(first.httpShouldHandleCookies)
    XCTAssertEqual(first.allHTTPHeaderFields, ["User-Agent": "Miyuvo"])
    usage.setEnabled(false)
    XCTAssertNil(usage.nextRequest(now: day(1)))
    network.offline = true
    usage.setEnabled(true)
    network.offline = false
    usage = UsageCounts(defaults: defaults, network: network)
    XCTAssertTrue(usage.enabled)
    XCTAssertNil(usage.nextRequest(now: day(0)))
    for (offset, event) in [
      (1, "active"), (7, "return7"), (8, "active"), (30, "return30"), (31, "active"),
    ] {
      XCTAssertEqual(usage.nextRequest(now: day(offset))?.url?.lastPathComponent, event)
      XCTAssertNil(usage.nextRequest(now: day(offset).addingTimeInterval(3600)))
    }
    XCTAssertNil(usage.nextRequest(now: day(29)))
  }
}
