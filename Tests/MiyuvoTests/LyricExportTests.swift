import XCTest

@testable import Miyuvo

final class LyricExportTests: XCTestCase {
  @MainActor private func withPlayer(_ check: (Player, URL) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let player = Player(Library(root: root), system: false)
    defer { player.shutdown() }
    player.queue = [
      Song(
        id: "one", name: "日/光", artist: "小林", album: "", art: "", duration: 200, url: nil,
        source: "local")
    ]
    try check(player, root)
  }

  @MainActor func testTimedLyricsRoundTripAfterCalibration() throws {
    try withPlayer { player, root in
      player.lyrics = Line.parse(
        "[offset:500]\n[00:00.5]第一行\n[00:03.525]Hello\n[00:03.525]你好\n[01:00.6]End")
      player.delay = -0.1
      let export = try XCTUnwrap(LyricExport(player: player, format: .lrc))
      XCTAssertEqual(export.filename, "日 光 - 小林.lrc")
      XCTAssertEqual(
        export.text, "[00:00.000]第一行\n[00:02.925]Hello\n[00:02.925]你好\n[01:00.000]End\n")
      let url = root.appending(path: export.filename)
      try export.write(to: url)
      let saved = Line.parse(try String(contentsOf: url, encoding: .utf8))
      XCTAssertEqual(saved.map(\.text), player.lyrics.map(\.text))
      XCTAssertEqual(saved.map(\.time), [0, 2.925, 60])
      XCTAssertEqual(player.delay, -0.1)
    }
  }

  @MainActor func testExportFollowsTranslationChoiceAndSurvivesSongChange() throws {
    try withPlayer { player, root in
      player.lyrics = Line.parse("[00:00]Day\n[00:00]白天\n[00:01][00:03]Night")
      player.delay = 0.3
      let both = try XCTUnwrap(LyricExport(player: player, format: .txt))
      player.words.translation = false
      XCTAssertEqual(LyricExport(player: player, format: .txt)?.text, "Day\nNight\nNight\n")
      XCTAssertEqual(
        LyricExport(player: player, format: .lrc)?.text,
        "[00:00.300]Day\n[00:01.300]Night\n[00:03.300]Night\n")
      player.queue = [Catalog.stations[0]]
      player.lyrics = []
      let url = root.appending(path: both.filename)
      try both.write(to: url)
      XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "Day\n白天\nNight\nNight\n")
      XCTAssertThrowsError(try both.write(to: root.appending(path: "music.mp3")))
    }
  }

  @MainActor func testSkipsUnavailableLyricsAndHandlesLongTimestamps() throws {
    try withPlayer { player, _ in
      XCTAssertNil(LyricExport(player: player, format: .txt))
      player.lyrics = Line.parse("[00:00]纯音乐，请欣赏")
      XCTAssertNil(LyricExport(player: player, format: .lrc))
      player.lyrics = Line.parse("[99:59.9998]尾声")
      XCTAssertEqual(LyricExport(player: player, format: .lrc)?.text, "[100:00.000]尾声\n")
      player.queue = []
      XCTAssertNil(LyricExport(player: player, format: .txt))
    }
  }
}
