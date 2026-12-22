import MiyuvoNetwork
import XCTest

@testable import Miyuvo

private final class TestSourceProtocol: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let url = request.url!
    let response = HTTPURLResponse(
      url: url, statusCode: url.path == "/missing" ? 404 : 200,
      httpVersion: nil,
      headerFields: ["Content-Type": url.path == "/page" ? "text/html" : "text/plain"])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data("/**\n * @name 测试源\n * @version 2\n */\n".utf8))
    client?.urlProtocol(self, didLoad: Data("throw new Error('preview must not run this');".utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

final class SourceDownloadTests: XCTestCase {
  let origin = URL(string: "https://music.example/source?key=test-value")!
  let js = "/**\n * @name 测试音源\n */\nlx.on('request', () => {});"

  func testLinks() throws {
    XCTAssertEqual(
      try SourceDownload.link(" https://github.com/a/b/blob/main/demo%20c.js#L1\n").absoluteString,
      "https://raw.githubusercontent.com/a/b/main/demo%20c.js")
    XCTAssertEqual(try SourceDownload.link(origin.absoluteString), origin)
    for invalid in [
      "", "https://", "file:///tmp/sample.js", "http://music.example/source",
      "https://u:p@example.org/a", "abc", "https://a.example/ a",
    ] {
      XCTAssertThrowsError(try SourceDownload.link(invalid))
    }
  }

  func testStreamingPreview() async throws {
    func load(_ path: String) async throws -> SourceDownload {
      let config = NetworkRoute(mode: .direct).configuration()
      config.protocolClasses = [TestSourceProtocol.self]
      return try await SourceDownload.fetch("https://music.example/" + path, configuration: config)
    }
    let preview = try await load("script")
    XCTAssertEqual(preview.host, "music.example")
    XCTAssertEqual(preview.scripts.first?.name, "测试源")
    for (path, message) in [("page", "网页"), ("missing", "404")] {
      do {
        _ = try await load(path)
        XCTFail("Accepted \(path)")
      } catch {
        XCTAssertTrue(error.localizedDescription.contains(message), error.localizedDescription)
      }
    }
  }

  func testInvalidSourceData() throws {
    for sample in ["", "<html>lx</html>", "hello", "lx.on(", "lx();\0", #"{"userApis":[]}"#] {
      XCTAssertThrowsError(try SourceDownload.parse(Data(sample.utf8), from: origin))
    }
    XCTAssertThrowsError(try SourceDownload.parse(Data([255]), from: origin))
    XCTAssertThrowsError(
      try SourceDownload.parse(Data(count: SourceDownload.limit + 1), from: origin))
  }

  func testListsCannotOverwriteLocalIDs() throws {
    let entry = Script(id: "local", name: "LX", script: js)
    let other = Script(id: "another", name: "其他", script: "lx.send();")
    let data = try JSONEncoder().encode(["userApis": [entry, other]])
    let scripts = try SourceDownload.parse(data, from: origin)
    XCTAssertEqual(scripts.map(\.name), ["测试音源", "其他"])
    XCTAssertNotEqual(scripts.first?.id, entry.id)
    let duplicate = try JSONEncoder().encode(["userApis": [entry, entry]])
    XCTAssertThrowsError(try SourceDownload.parse(duplicate, from: origin))
  }

  @MainActor func testMergeAndReactivation() throws {
    let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let saved = UserDefaults.standard.string(forKey: "source")
    defer {
      UserDefaults.standard.set(saved, forKey: "source")
      try? FileManager.default.removeItem(at: temp)
    }
    let library = Library(root: temp)
    library.activeID = ""
    let first = try SourceDownload.parse(Data(("\u{feff}" + js).utf8), from: origin)
    try library.mergeSources(first)
    XCTAssertNil(library.active)
    library.activeID = first[0].id
    try library.mergeSources(first)
    XCTAssertEqual(library.active?.name, "测试音源")
    let changed = try SourceDownload.parse(Data((js + "\n// v2").utf8), from: origin)
    try library.mergeSources(changed)
    XCTAssertNil(library.active)
    XCTAssertEqual(library.scripts.count, 1)
    let disk = try String(contentsOf: temp.appending(path: "Sources.json"), encoding: .utf8)
    XCTAssertFalse(disk.contains("test-value"))
    XCTAssertTrue(disk.contains("v2"))
    library.activeID = changed[0].id
    try FileManager.default.removeItem(at: temp)
    XCTAssertThrowsError(try library.mergeSources(first))
    XCTAssertEqual(library.active?.script, changed[0].script)
  }

  @MainActor func testMovingSameNamedBackupsPersistsOnlyTheirPriority() throws {
    let suite = "MiyuvoTests." + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let dir = FileManager.default.temporaryDirectory.appending(path: suite)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: dir)
    }
    let library = Library(root: dir, searchDefaults: defaults)
    let sources = ["主音源", "山谷", "海岸", "山谷", "远方"].enumerated().map {
      Script(id: String($0.offset), name: $0.element, script: "// sample \($0.offset)")
    }
    try library.mergeSources(sources)
    library.activeID = "0"
    library.fallbackIDs = ["1", "2", "3"]
    library.sourceStatus = ["3": "最近播放成功"]
    library.moveFallback("3", .first)
    library.moveFallback("1", .down)
    let restored = Library(root: dir, searchDefaults: defaults)
    XCTAssertEqual(restored.fallbackIDs, ["3", "2", "1"])
    XCTAssertEqual(defaults.string(forKey: "source"), "0")
    XCTAssertEqual(restored.scripts, sources)
    XCTAssertEqual(restored.sourceLabel(sources[3]), "山谷（2）")
    XCTAssertEqual(restored.sourceStatus["3"], "最近播放成功")
    for term in ["备用音源", "音源排序", "上移", "下移", "置顶", "置底"] {
      XCTAssertTrue(Setting.results(term).contains(.manage))
    }
  }

  @MainActor func testRemoveIndividualSourcesAndKeepFallbackOrder() throws {
    let suite = "MiyuvoTests." + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let dir = FileManager.default.temporaryDirectory.appending(path: suite)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: dir)
    }
    let library = Library(root: dir, searchDefaults: defaults)
    let sources = ["主音源", "山谷", "海岸", "山谷", "远方"].enumerated().map {
      Script(id: String($0.offset), name: $0.element, script: "// sample \($0.offset)")
    }
    try library.mergeSources(sources)
    library.activeID = "0"
    library.fallbackIDs = ["4", "1", "2"]
    library.sourceStatus = ["2": "已取得地址", "3": "取址失败"]
    library.capabilities = ["1": "320k", "2": "flac"]
    library.successes = ["1": Date(), "2": Date()]
    XCTAssertEqual(library.sourceLabel(sources[1]), "山谷（1）")
    XCTAssertEqual(library.sourceLabel(sources[3]), "山谷（2）")
    try library.removeSource(sources[3])
    XCTAssertEqual(library.active?.id, "0")
    XCTAssertEqual(library.fallbackIDs, ["4", "1", "2"])
    XCTAssertEqual(library.sourceLabel(sources[1]), "山谷")
    XCTAssertEqual(library.sourceStatus, ["2": "已取得地址"])
    XCTAssertThrowsError(try library.removeSource(sources[3]))
    try library.removeSource(sources[1])
    XCTAssertEqual(library.active?.id, "0")
    XCTAssertEqual(defaults.string(forKey: "source"), "0")
    let restored = Library(root: dir, searchDefaults: defaults)
    XCTAssertEqual(restored.scripts.map(\.id), ["0", "2", "4"])
    XCTAssertEqual(restored.fallbackIDs, ["4", "2"])
    XCTAssertEqual(restored.capabilities, ["2": "flac"])
    XCTAssertEqual(Set(restored.successes.keys), ["2"])
    try library.removeSource(sources[0])
    XCTAssertEqual(library.activeID, "")
    try library.removeSource(sources[2])
    XCTAssertEqual(library.scripts.map(\.id), ["4"])
    XCTAssertEqual(library.fallbackIDs, ["4"])
  }

  @MainActor func testRemovalRejectsChangedScriptAndFailedWrite() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let library = Library(root: dir)
    let old = Script(id: "v", name: "山谷", script: "// old")
    let new = Script(id: "v", name: "山谷", script: "// new")
    try library.mergeSources([old])
    try library.mergeSources([new])
    library.activeID = new.id
    XCTAssertThrowsError(try library.removeSource(old))
    XCTAssertEqual(library.active?.script, new.script)
    try FileManager.default.removeItem(at: dir)
    XCTAssertThrowsError(try library.removeSource(new))
    XCTAssertEqual(library.active?.id, new.id)
    XCTAssertEqual(library.scripts.count, 1)
  }

  @MainActor func testContextualHints() {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let player = Player(Library(root: root), system: false)
    XCTAssertEqual(player.playAction, "播放")
    XCTAssertEqual(player.playIcon, "play.fill")
    player.playing = true
    XCTAssertEqual(player.playAction, "暂停")
    XCTAssertEqual(player.playIcon, "pause.fill")
    player.waiting = true
    XCTAssertEqual(player.playAction, "取消加载")
    XCTAssertEqual(player.playIcon, "stop.fill")
    player.waiting = false
    player.queue = [Catalog.stations[0]]
    XCTAssertEqual(player.playAction, "停止直播")
    XCTAssertEqual(player.playIcon, "stop.fill")
    player.playing = false
    XCTAssertEqual(player.playIcon, "play.fill")
    player.shuffle = true
    XCTAssertEqual(player.shuffleAction, "关闭随机播放")
    XCTAssertTrue(LoopMode.one.hint.contains(LoopMode.off.label))
  }
}
