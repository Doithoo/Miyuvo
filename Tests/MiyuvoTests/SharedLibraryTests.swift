import XCTest

@testable import Miyuvo

final class SharedLibraryTests: XCTestCase {
  func track(_ id: Int) -> Song {
    LX.song(
      source: "wy", name: "Track", artist: "Test", duration: 300,
      meta: [
        "songId": id, "picUrl": "https://test.invalid?q=private", "secret": "private",
        "albumId": 123,
      ])
  }
  func testMinimizationAndAdditions() throws {
    var local = track(18)
    local.source = "local"
    local.id = "file:///Users/private"
    var source = track(1)
    source.art = "/private/secret"
    let input = CollectionData(
      local: [local], likes: [local, source], recent: [local],
      lists: [
        Playlist(id: "shared", name: "A", songs: [source, local, source]),
        Playlist(name: "Rule", rule: SmartRule()),
      ], last: local)
    let wire = SharedLibrary(id: UUID(), data: input)
    XCTAssertTrue(wire.valid)
    let raw = String(decoding: try JSONEncoder().encode(wire), as: UTF8.self)
    for s in ["private", "secret", "/Users", "https", "file:", "Rule"] {
      XCTAssertFalse(raw.contains(s))
    }
    var destination = CollectionData(lists: [Playlist(id: "shared", name: "B", songs: [track(2)])])
    XCTAssertEqual(wire.integrate(&destination, since: .init()), 2)
    XCTAssertEqual(destination.lists.first?.name, "B")
    XCTAssertEqual(destination.lists.first?.songs.map(\.id), ["wy:2", "wy:1"])
    XCTAssertEqual(destination.likes.first?.id, "wy:1")
    XCTAssertTrue(destination.likes.first?.needsSource == true)
    destination.likes = []
    XCTAssertEqual(wire.integrate(&destination, since: wire.membership), 0)
    XCTAssertTrue(destination.likes.isEmpty)
  }
  @MainActor func testPairingAndConvergence() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let folder = root.appending(path: "Shared")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let a = Player(Library(root: root.appending(path: "A")), system: false)
    let b = Player(Library(root: root.appending(path: "B")), system: false)
    defer {
      a.shutdown()
      b.shutdown()
    }
    func wait(_ sync: LibrarySync) async throws {
      for _ in 0..<100 {
        try await Task.sleep(for: .milliseconds(20))
        if !sync.busy { break }
      }
      XCTAssertFalse(sync.busy)
      XCTAssertFalse(sync.message.contains("未完成"), sync.message)
    }
    a.sync.start(a)
    b.sync.start(b)
    XCTAssertNil(a.sync.folder)
    a.library.data.likes = [track(1)]
    a.queue = [track(3)]
    a.progress.elapsed = 21
    b.library.data.likes = [track(2)]
    a.sync.connect(folder)
    try await wait(a.sync)
    b.sync.connect(folder)
    try await wait(b.sync)
    let peer = try XCTUnwrap(b.sync.peers.first)
    XCTAssertNil(peer.position)
    XCTAssertEqual(b.library.data.likes.count, 1)
    b.sync.pair(peer, true)
    try await wait(b.sync)
    XCTAssertEqual(b.library.data.likes.count, 2)
    a.sync.setProgress(true)
    try await wait(a.sync)
    a.sync.pair(try XCTUnwrap(a.sync.peers.first), true)
    try await wait(a.sync)
    XCTAssertEqual(a.library.data.likes.count, 2)
    b.sync.schedule()
    try await wait(b.sync)
    XCTAssertEqual(b.sync.peers.first?.position?.elapsed, 21)
    XCTAssertEqual(b.library.data.likes.count, 2)
    XCTAssertEqual(
      try FileManager.default.contentsOfDirectory(atPath: b.library.snapshots.path).count, 1)
    b.sync.connect(nil)
    XCTAssertTrue(b.sync.peers.isEmpty)
    XCTAssertNil(b.sync.folder)
  }
}
