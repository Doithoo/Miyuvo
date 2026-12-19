import XCTest

@testable import Miyuvo

final class TrackListTests: XCTestCase {
  private let rows = [
    Song(
      id: "a", name: "Track 10", artist: "Ana", album: "Spring", art: "", duration: 180, url: nil,
      source: "wy"),
    Song(
      id: "b", name: "Track 2", artist: "Ben", album: "Autumn", art: "", duration: 60, url: nil,
      source: "wy"),
    Song(
      id: "c", name: "Dreams", artist: "Ana", album: "Autumn", art: "", duration: 180, url: nil,
      source: "wy"),
  ]

  func testSortingAndFilteringPreserveUnderlyingOrder() {
    let data = CollectionData(likes: [rows[1], rows[2]], playCounts: ["b": 5, "c": 3])
    var order = TrackOrder()
    func result(_ scope: TrackFilter = .all, term: String = "") -> [String] {
      order.rows(
        rows, term: term, filter: scope, data: data, cached: ["a", "b"], downloaded: ["b", "c"]
      ).map(\.id)
    }
    order.choose(.title)
    XCTAssertEqual(result(), ["c", "b", "a"])
    order.choose(.title)
    XCTAssertEqual(result(), ["a", "b", "c"])
    order.choose(.artist)
    XCTAssertEqual(result(), ["a", "c", "b"])
    order.choose(.album)
    XCTAssertEqual(result(), ["b", "c", "a"])
    order.choose(.duration)
    XCTAssertEqual(result(), ["b", "a", "c"])
    order.choose(.duration)
    XCTAssertEqual(result(), ["a", "c", "b"])
    order.choose(.plays)
    XCTAssertEqual(result(), ["b", "c", "a"])
    XCTAssertEqual(result(.cached), ["b", "a"])
    XCTAssertEqual(result(.liked, term: "  Ana "), ["c"])
    XCTAssertEqual(result(.downloaded, term: "TRACK"), ["b"])
    XCTAssertEqual(result(.cached, term: "autumn"), ["b"])
    XCTAssertEqual(result(.downloaded, term: "spring"), [])
    order.choose(.plays)
    XCTAssertEqual(result(), ["a", "c", "b"])
    order.choose(.liked)
    XCTAssertEqual(result(), ["b", "c", "a"])
    order.choose(.original)
    XCTAssertEqual(result(), ["a", "b", "c"])
  }

  func testLocalSizeOnlyUsesAvailableFiles() async throws {
    let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    try Data(repeating: 0, count: 476).write(to: file)
    let sizes = await TrackOrder.localSizes([file, file.appendingPathExtension("missing")])
    XCTAssertEqual(sizes, [file: 476])
  }

  func testSummaryUsesVisibleDurations() {
    XCTAssertEqual(TrackOrder.summary(rows, total: 12), "3 / 12 首  ·  7:00")
    var long = rows[0]
    long.duration = 3793
    XCTAssertEqual(TrackOrder.summary([long], total: 1), "1 首  ·  1:03:13")
    XCTAssertEqual(TrackOrder.summary([], total: 3), "0 / 3 首")
    XCTAssertEqual(TrackOrder.summary([Catalog.stations[0]], total: 1), "1 首")
  }

  @MainActor func testCountsSurviveRestartAndMergeWithoutInferringOldPlays() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let lib = Library(root: dir)
    let legacy = CollectionData(recent: rows)
    let old = try JSONDecoder().decode(CollectionData.self, from: JSONEncoder().encode(legacy))
    XCTAssertNil(old.playCounts)
    lib.data = old
    let song = rows[0]
    XCTAssertEqual(lib.data.plays(song), 0)
    lib.record(song)
    lib.record(song, newPlay: false)
    XCTAssertEqual(lib.data.plays(song), 1)
    lib.record(song)
    lib.record(Catalog.stations[0])
    lib.data.recent.removeAll()
    lib.flush()
    let persisted = Library(root: dir).data
    XCTAssertEqual(persisted.playCounts, ["a": 2])
    let archive = LibraryArchive(collection: CollectionData(playCounts: ["a": 1, "c": 3]))
    let merged = archive.merging(into: persisted)
    XCTAssertEqual(merged.playCounts, ["a": 2, "c": 3])
    XCTAssertEqual(archive.merging(into: merged).playCounts, merged.playCounts)
  }

  func testColumnsLeaveRoomForArtworkAndSongName() {
    for width in stride(from: CGFloat(890), through: 1800, by: 1) {
      let pane = width - Layout.sidebar
      let w = pane - Layout.inset(pane) * 2
      let columns = TrackColumns(width: w, album: true, plays: true, cover: true)
      let trailing = TrackColumns.timeWidth + TrackColumns.playsWidth + columns.albumWidth
      let artist = columns.artist ? columns.artistWidth + 13 : 0
      let other: CGFloat = 14 + 24 + 28 + 24 + 12 * 4 + 40 + 13 * 4 + 12
      XCTAssertGreaterThan(w - trailing - artist - other, 130)
    }
  }
}
