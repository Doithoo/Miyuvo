import XCTest

@testable import Miyuvo

@MainActor final class DownloadFallbackTests: XCTestCase {
  private let song = LX.song(
    source: "kg", name: "Test (Live)", artist: "Artist", duration: 14, meta: ["songId": "42"])

  private func fixture() -> Library {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let lib = Library(root: root)
    lib.scripts = ["a", "b", "c", "d", "e", "off"].map { Script(id: $0, name: $0, script: $0) }
    lib.activeID = "a"
    lib.fallbackIDs = ["c", "missing", "a", "c", "b"]
    lib.downloads.options.lyrics = false
    lib.downloads.options.artwork = false
    lib.downloads.options.quality = "128k"
    return lib
  }

  private func server() throws -> URL {
    guard let port = ProcessInfo.processInfo.environment["MIYUVO_STREAM_PORT"], UInt16(port) != nil
    else { throw XCTSkip("Run scripts/check-streams.py for loopback downloads") }
    return URL(string: "http://127.0.0.1:\(port)")!
  }

  private func waitFor(_ predicate: () -> Bool) async throws {
    for _ in 0..<500 {
      if predicate() { return }
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTFail("Download timed out")
  }

  private func finish(_ store: Downloads) async throws {
    try await waitFor { store.jobs.isEmpty || store.jobs.first?.error != nil }
  }

  func testFallbackMovesMatchPlaybackAndDownloadOrder() async throws {
    let lib = fixture()
    let player = Player(lib, system: false)
    defer {
      player.shutdown()
      try? FileManager.default.removeItem(at: lib.root)
    }
    lib.fallbackIDs = ["b", "c", "d", "e"]
    lib.moveFallback("d", .up)
    XCTAssertEqual(lib.fallbackIDs, ["b", "d", "c", "e"])
    lib.moveFallback("b", .down)
    XCTAssertEqual(lib.fallbackIDs, ["d", "b", "c", "e"])
    lib.moveFallback("e", .first)
    XCTAssertEqual(lib.fallbackIDs, ["e", "d", "b", "c"])
    lib.moveFallback("b", .last)
    XCTAssertEqual(lib.fallbackIDs, ["e", "d", "c", "b"])

    var plays = [String]()
    var downloads = [String]()
    player.resolveStream = { request in
      plays.append(request.source.id)
      throw Problem("取址失败")
    }
    lib.downloads.resolveStream = { request in
      downloads.append(request.source.id)
      throw Problem("取址失败")
    }
    player.play([song])
    try await waitFor { player.failure != nil }
    lib.downloads.enqueue([song])
    try await finish(lib.downloads)
    XCTAssertEqual(plays, ["a", "e", "d", "c", "b"])
    XCTAssertEqual(downloads, plays)
    XCTAssertEqual(lib.activeID, "a")
  }

  func testFallbackMovesRespectBoundariesAndHiddenPrimary() throws {
    let lib = fixture()
    defer { try? FileManager.default.removeItem(at: lib.root) }
    let previous = lib.fallbackIDs
    lib.moveFallback("a", .down)
    lib.moveFallback("off", .first)
    lib.moveFallback("missing", .up)
    lib.moveFallback("c", .up)
    lib.moveFallback("b", .down)
    XCTAssertEqual(lib.fallbackIDs, previous)
    lib.moveFallback("c", .down)
    XCTAssertEqual(lib.fallbackSources(after: try XCTUnwrap(lib.active)).map(\.id), ["b", "c"])
    lib.fallbackIDs = ["c", "a", "d", "b"]
    lib.moveFallback("d", .up)
    XCTAssertEqual(lib.fallbackIDs, ["d", "a", "c", "b"])
    lib.activeID = "d"
    XCTAssertEqual(lib.fallbackSources(after: try XCTUnwrap(lib.active)).map(\.id), ["a", "c", "b"])
    lib.activeID = ""
    lib.moveFallback("b", .first)
    XCTAssertEqual(lib.fallbackIDs, ["d", "a", "c", "b"])
    lib.activeID = "a"
    lib.fallbackIDs = ["b"]
    for action in [FallbackMove.up, .down, .first, .last] { lib.moveFallback("b", action) }
    XCTAssertEqual(lib.fallbackIDs, ["b"])
  }

  func testOrderedFailureAndManualRetryAfterRelaunch() async throws {
    let lib = fixture()
    let root = lib.root
    defer { try? FileManager.default.removeItem(at: root) }
    var calls = [String]()
    let store = lib.downloads
    store.resolveStream = { request in
      calls.append(request.source.id)
      XCTAssertEqual(request.song, self.song)
      XCTAssertEqual(request.quality, "128k")
      XCTAssertFalse(request.matchCatalogs)
      XCTAssertEqual(request.network, AppNetwork.shared.route)
      throw Problem("取址失败")
    }
    store.enqueue([song])
    try await finish(store)
    XCTAssertEqual(calls, ["a", "c", "b"])
    XCTAssertTrue(store.jobs.first?.error?.contains("3 个音源") == true)
    XCTAssertTrue(store.backupLabels.isEmpty)
    XCTAssertEqual(lib.activeID, "a")
    XCTAssertEqual(lib.fallbackIDs, ["c", "missing", "a", "c", "b"])
    let reopened = Library(root: root)
    reopened.scripts = lib.scripts
    reopened.activeID = "b"
    reopened.fallbackIDs = ["c"]
    reopened.downloads.resolveStream = store.resolveStream
    XCTAssertEqual(reopened.downloads.displayState(for: song.id), .failed)
    reopened.downloads.options.limit = 1
    await Task.yield()
    XCTAssertEqual(calls.count, 3)
    reopened.downloads.retry(song.id)
    try await finish(reopened.downloads)
    XCTAssertEqual(calls, ["a", "c", "b", "b", "c"])
  }

  func testSkipRevokedOrReplacedBackups() async throws {
    let lib = fixture()
    defer { try? FileManager.default.removeItem(at: lib.root) }
    lib.fallbackIDs = ["b", "c", "d", "e"]
    var calls = [String]()
    lib.downloads.resolveStream = { request in
      calls.append(request.source.id)
      if request.source.id == "a" {
        lib.fallbackIDs = ["c", "d", "e", "off"]
        lib.scripts[2].script = "updated"
      }
      if request.source.id == "d" {
        lib.fallbackIDs.removeAll { $0 == "d" }
        return Resolution.Stream(url: URL(fileURLWithPath: "/unused"), route: "d")
      }
      throw URLError(.timedOut)
    }
    defer { lib.downloads.resolveStream = { try await $0.stream() } }
    lib.downloads.enqueue([song])
    try await finish(lib.downloads)
    XCTAssertEqual(calls, ["a", "d", "e"])
    XCTAssertTrue(lib.downloads.records.isEmpty)
  }

  func testStopOnPrimaryChangeAndLocalErrors() async throws {
    let lib = fixture()
    defer { try? FileManager.default.removeItem(at: lib.root) }
    var calls = [String]()
    let store = lib.downloads
    store.resolveStream = { [weak lib] request in
      calls.append(request.source.id)
      lib?.activeID = "b"
      throw Problem("取址失败")
    }
    store.enqueue([song])
    try await finish(store)
    XCTAssertEqual(calls, ["a"])
    XCTAssertTrue(store.jobs.first?.error?.contains("主音源") == true)
    for error in [
      URLError(.cannotWriteToFile), URLError(.notConnectedToInternet),
      ProxyAuthenticationRequired(), CancellationError(),
    ] as [Error] {
      calls.removeAll()
      store.resolveStream = { request in
        calls.append(request.source.id)
        throw error
      }
      store.retry(song.id)
      try await finish(store)
      XCTAssertEqual(calls, ["b"])
    }
    lib.activeID = ""
    store.retry(song.id)
    try await finish(store)
    XCTAssertEqual(calls, ["b"])
    XCTAssertTrue(store.jobs.first?.error?.contains("选择") == true)
  }

  func testPauseAndCancelDuringResolution() async throws {
    let lib = fixture()
    defer { try? FileManager.default.removeItem(at: lib.root) }
    let store = lib.downloads
    var calls = [String]()
    store.resolveStream = { request in
      calls.append(request.source.id)
      try? await Task.sleep(for: .seconds(2))
      throw Problem("取址失败")
    }
    store.enqueue([song])
    try await waitFor { calls.count == 1 }
    store.pause(song.id)
    XCTAssertEqual(store.displayState(for: song.id), .paused)
    store.retry(song.id)
    try await waitFor { calls.count == 2 }
    store.cancel(song.id)
    try await Task.sleep(for: .milliseconds(50))
    XCTAssertTrue(store.jobs.isEmpty)
    XCTAssertTrue(store.records.isEmpty)
    XCTAssertEqual(calls, ["a", "a"])
  }

  func testOfflineDuringResolutionDoesNotStartAnotherSource() async throws {
    let lib = fixture()
    let network = AppNetwork.shared
    let previous = network.offline
    defer {
      network.offline = previous
      try? FileManager.default.removeItem(at: lib.root)
    }
    var calls = [String]()
    lib.downloads.resolveStream = { request in
      calls.append(request.source.id)
      network.offline = true
      throw Problem("取址失败")
    }
    lib.downloads.enqueue([song])
    try await finish(lib.downloads)
    XCTAssertEqual(calls, ["a"])
    XCTAssertTrue(lib.downloads.records.isEmpty)
    XCTAssertNotNil(lib.downloads.jobs.first?.error)
  }

  func testPauseDuringBackupTransferAndContinueQueue() async throws {
    let base = try server()
    let lib = fixture()
    defer { try? FileManager.default.removeItem(at: lib.root) }
    let store = lib.downloads
    store.options.limit = 1
    var second = song
    second.id += "2"
    second.name += " 2"
    var calls = [String]()
    store.resolveStream = { request in
      let id = request.source.id
      calls.append(id)
      if request.song.id == second.id {
        return Resolution.Stream(url: base.appending(path: "second.wav"), route: id)
      }
      if id == "a" { throw Problem("取址失败") }
      return Resolution.Stream(url: base.appending(path: "track"), route: id)
    }
    store.enqueue([song, second])
    try await waitFor { (store.jobs.first?.progress ?? 0) > 0.02 }
    XCTAssertEqual(store.backupLabels[song.id], "c")
    store.pause(song.id)
    try await waitFor { store.file(second) != nil }
    XCTAssertEqual(store.jobs.first?.paused, true)
    XCTAssertNil(store.jobs.first?.progress)
    XCTAssertTrue(store.backupLabels.isEmpty)
    store.cancel(song.id)
    try await Task.sleep(for: .milliseconds(80))
    XCTAssertEqual(calls, ["a", "c", "a"])
    XCTAssertTrue(store.jobs.isEmpty)
    XCTAssertFalse(
      FileManager.default.fileExists(
        atPath: ResumeTransfer(folder: store.resumeFolder, id: song.id).file.path))
  }

  func testAudiusNeverUsesCustomSources() async throws {
    let lib = fixture()
    defer { try? FileManager.default.removeItem(at: lib.root) }
    var track = song
    track.source = "audius"
    track.id = "au:invalid-id"
    lib.downloads.resolveStream = { _ in
      XCTFail("Unexpected custom source")
      throw Problem("取址失败")
    }
    lib.downloads.enqueue([track])
    try await finish(lib.downloads)
    XCTAssertEqual(lib.downloads.jobs.first?.error, "曲目标识无效。")
  }

  func testInvalidMediaAndResolutionFailuresFallThroughToOneValidFile() async throws {
    let base = try server()
    let lib = fixture()
    defer { try? FileManager.default.removeItem(at: lib.root) }
    let store = lib.downloads
    lib.fallbackIDs = ["c", "b", "e", "d", "off"]
    var calls = [String]()
    store.resolveStream = { [weak store] request in
      let id = request.source.id
      calls.append(id)
      XCTAssertEqual(store?.backupLabels[request.song.id], id == "a" ? nil : id)
      XCTAssertNil(store?.jobs.first?.progress)
      guard let path = ["c": "expired", "b": "invalid", "e": "preview.wav", "d": "first.wav"][id]
      else { throw Problem("取址失败") }
      return Resolution.Stream(url: base.appending(path: path), route: id)
    }
    lib.guide.resetTips()
    store.ask([song, song], group: "Album")
    store.enqueue()
    XCTAssertNil(lib.guide.tip)
    try await finish(store)
    XCTAssertEqual(lib.guide.tip, .download)
    XCTAssertEqual(calls, ["a", "c", "b", "e", "d"])
    XCTAssertTrue(store.jobs.isEmpty)
    XCTAssertTrue(store.backupLabels.isEmpty)
    XCTAssertEqual(store.records.map(\.song), [song])
    XCTAssertEqual(store.records.first?.group, "Album")
    let file = try XCTUnwrap(store.file(song))
    XCTAssertEqual(file.pathExtension, "wav")
    XCTAssertEqual(
      try FileManager.default.contentsOfDirectory(atPath: store.options.folder.path).count, 1)
    XCTAssertEqual(lib.activeID, "a")
  }

  func testPrimarySuccessAndSaveFailureDoNotTryBackups() async throws {
    let base = try server()
    let lib = fixture()
    defer { try? FileManager.default.removeItem(at: lib.root) }
    let store = lib.downloads
    var calls = [String]()
    store.resolveStream = { request in
      calls.append(request.source.id)
      return Resolution.Stream(url: base.appending(path: "first.wav"), route: request.source.id)
    }
    let blocked = lib.root.appending(path: "not-a-folder")
    try Data().write(to: blocked)
    store.options.folder = blocked
    store.enqueue([song])
    try await finish(store)
    XCTAssertNotNil(store.jobs.first?.error)
    XCTAssertTrue(store.records.isEmpty)
    XCTAssertEqual(calls, ["a"])
    store.options.folder = lib.root.appending(path: "Music")
    store.retry(song.id)
    try await finish(store)
    XCTAssertEqual(calls, ["a", "a"])
    XCTAssertTrue(store.jobs.isEmpty)
    XCTAssertTrue(store.records.first?.available == true)
  }
}
