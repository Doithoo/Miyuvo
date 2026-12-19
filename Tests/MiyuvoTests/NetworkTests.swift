import MiyuvoNetwork
import XCTest

@testable import Miyuvo

final class NetworkTests: XCTestCase {
  func testValidation() throws {
    var draft = NetworkDraft(NetworkRoute(mode: .manual))
    for bad in ["", "http://host", "bad host", "1.2.3.456", "name:88", "user@host", "host/"] {
      draft.host = bad
      XCTAssertThrowsError(try draft.value(previous: NetworkRoute()), bad)
    }
    for host in ["127.0.0.1", "localhost", "::1", "music.example.org"] {
      draft.host = " " + host + " "
      XCTAssertEqual(try draft.value(previous: NetworkRoute()).host, host)
    }
    for port in ["", "-1", "65536", "0", "8.5"] {
      draft.port = port
      XCTAssertThrowsError(try draft.value(previous: NetworkRoute()))
    }
    draft.mode = .system
    XCTAssertEqual(try draft.value(previous: NetworkRoute()), NetworkRoute())
  }

  @MainActor func testNetworkDefaults() throws {
    let id = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
    defer { defaults.removePersistentDomain(forName: id) }
    let network = AppNetwork(defaults: defaults)
    XCTAssertNil(network.session.configuration.connectionProxyDictionary)
    let proxy = NetworkRoute(mode: .manual, host: "example.org", port: 8888)
    network.apply(proxy)
    let restored = AppNetwork(defaults: defaults)
    XCTAssertEqual(restored.route, proxy)
    let prefs = try XCTUnwrap(restored.session.configuration.connectionProxyDictionary)
    XCTAssertEqual(prefs["HTTPProxy"] as? String, "example.org")
    XCTAssertEqual(prefs["HTTPSPort"] as? Int, 8888)
    network.apply(NetworkRoute(mode: .direct))
    XCTAssertEqual(
      network.session.configuration.connectionProxyDictionary?["HTTPEnable"] as? Int, 0)
    network.apply(NetworkRoute())
    XCTAssertNil(network.session.configuration.connectionProxyDictionary)
  }

  @MainActor func testManualStreaming() async throws {
    guard let value = ProcessInfo.processInfo.environment["MIYUVO_PROXY_TEST_PORT"],
      let port = Int(value), (1...65535).contains(port)
    else { throw XCTSkip("Manual proxy integration") }
    let net = AppNetwork.shared
    let previous = net.route
    defer { net.apply(previous) }
    net.apply(NetworkRoute(mode: .manual, port: port))
    let latency = try await AppNetwork.probe(net.route)
    print("Audius proxy test (ms)", latency)
    let songs = try await Catalog.audius(mix: .sunset)
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let lib = Library(root: root)
    let player = Player(lib, system: false)
    defer { player.shutdown() }
    for song in [try XCTUnwrap(songs.first), Catalog.stations[0]] {
      lib.notice = nil
      player.play([song])
      for _ in 0..<70 {
        try await Task.sleep(for: .milliseconds(400))
        if lib.notice != nil || player.progress.elapsed > 0.6 { break }
      }
      print("manual", song.source, player.progress.elapsed, lib.notice ?? "OK")
      XCTAssertGreaterThan(player.progress.elapsed, 0, song.source)
    }
  }
}
