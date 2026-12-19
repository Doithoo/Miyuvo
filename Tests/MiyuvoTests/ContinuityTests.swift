import XCTest

@testable import Miyuvo

final class ContinuityTests: XCTestCase {
  @MainActor func testSkippedAndExplicit() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let player = Player(Library(root: root), system: false)
    defer { player.shutdown() }
    player.shuffle = false
    player.loop = .off
    player.queue = Array(Catalog.stations.prefix(5)).map { song in
      var copy = song
      copy.source = "local"
      copy.url = nil
      return copy
    }
    player.blocks.artists.insert(player.queue[1].artist)
    XCTAssertEqual(player.advance(automatic: true), 2)
    player.next(automatic: true)
    try await Task.sleep(for: .milliseconds(250))
    XCTAssertEqual(player.index, 4)
    XCTAssertTrue(player.library.notice?.contains("连续三首") == true)
    player.library.notice = nil
    player.play(player.queue, at: 1)
    try await Task.sleep(for: .milliseconds(150))
    XCTAssertEqual(player.index, 1)
    XCTAssertFalse(player.playing)
    XCTAssertNil(player.library.data.playCounts)
    player.playing = true
    player.interruptOutput()
    XCTAssertFalse(player.playing)
    XCTAssertTrue(OutputDevice.outputs().allSatisfy { !$0.id.isEmpty })
  }
}
