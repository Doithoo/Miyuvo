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

  func testTrackPagesCoverEachIndexOnceAndClampAfterRemoval() {
    for (count, total) in [(0, 1), (24, 1), (50, 1), (51, 2), (100, 2), (107, 3), (200, 4)] {
      let pages = TrackPages(count: count, requested: -1)
      XCTAssertEqual(pages.index, 0)
      XCTAssertEqual(pages.total, total)
      let indices = (0..<pages.total).flatMap { page in
        TrackPages(count: count, requested: page).visible
      }
      XCTAssertEqual(indices, Array(0..<count))
    }
    XCTAssertEqual(TrackPages(count: 107, requested: 2).visible, 100..<107)
    XCTAssertEqual(TrackPages(count: 100, requested: 2).visible, 50..<100)
    XCTAssertEqual(TrackPages(count: 200, requested: 3, enabled: false).visible, 0..<200)
    let long = TrackPages(count: 10_001, requested: 200)
    XCTAssertEqual(long.total, 201)
    XCTAssertEqual(long.index, 200)
    XCTAssertEqual(long.visible, 10_000..<10_001)
  }

  private func history(_ count: Int) -> [Song] {
    (0..<count).map { index in
      var song = rows[index % rows.count]
      song.id = "history-\(index)"
      return song
    }
  }

  @MainActor func testRecentReplayAndUndoStayWithinOnePage() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let lib = Library(root: dir)
    defer {
      lib.flush()
      try? FileManager.default.removeItem(at: dir)
    }
    let tracks = history(34)
    for song in tracks.prefix(32) { lib.record(song) }
    XCTAssertEqual(lib.data.recent, Array(tracks[2..<32].reversed()))
    XCTAssertEqual(lib.data.listens?.count, 32)
    XCTAssertEqual(lib.data.plays(tracks[0]), 1)
    var replay = tracks[7]
    replay.name = "Updated"
    lib.record(replay)
    XCTAssertEqual(lib.data.recent.first, replay)
    XCTAssertEqual(lib.data.recent.count, 30)
    XCTAssertEqual(Set(lib.data.recent.map(\.id)).count, 30)
    XCTAssertEqual(lib.data.plays(replay), 2)
    lib.data.recent.removeAll()
    lib.record(tracks[32])
    lib.restoreLists()
    XCTAssertEqual(lib.data.recent.count, 30)
    XCTAssertEqual(lib.data.recent.first, tracks[32])
    lib.record(tracks[33])
    lib.restoreLists(redo: true)
    XCTAssertEqual(lib.data.recent, [tracks[33], tracks[32]])
    lib.restoreLists()
    XCTAssertEqual(lib.data.recent.count, 30)
    XCTAssertEqual(lib.data.recent.prefix(2), [tracks[33], tracks[32]])
    XCTAssertEqual(lib.data.listens?.count, 35)
    XCTAssertEqual(TrackPages(count: lib.data.recent.count, requested: 1).total, 1)
  }

  @MainActor func testLegacyHistoryAndArchiveKeepNewestUniqueTracksOnly() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let tracks = history(52)
    let old = CollectionData(
      likes: tracks, recent: [tracks[0]] + tracks, lists: [Playlist(name: "Full", songs: tracks)],
      last: tracks.last, playCounts: [tracks[51].id: 100])
    let file = dir.appending(path: "Library.json")
    try JSONEncoder().encode(old).write(to: file)
    let lib = Library(root: dir)
    let expected = Array(tracks.prefix(30))
    XCTAssertEqual(lib.data.recent, expected)
    XCTAssertNil(lib.undoLabel)
    lib.flush()
    XCTAssertEqual(
      try JSONDecoder().decode(CollectionData.self, from: Data(contentsOf: file)).recent, expected)
    lib.data.recent = []
    try lib.restore(LibraryArchive(collection: old), replace: true)
    lib.flush()
    let copy = Library(root: dir)
    XCTAssertEqual(copy.data.recent, expected)
    XCTAssertEqual(copy.data.likes, tracks)
    XCTAssertEqual(copy.data.lists, old.lists)
    XCTAssertEqual(copy.data.last, old.last)
    XCTAssertEqual(copy.data.playCounts, old.playCounts)
    XCTAssertNil(copy.undoLabel)
  }

  func testTrackPagesKeepQueueIndicesAfterFilteringAndSorting() {
    let songs = (0..<214).map { index in
      var song = rows[0]
      song.id = String(index)
      song.duration = Double(index)
      song.artist = index.isMultiple(of: 2) ? "Ana" : "Ben"
      return song
    }
    let queue = TrackOrder(field: .duration, descending: true).rows(
      songs, term: "Ana", filter: .all, data: CollectionData(), downloaded: [])
    XCTAssertEqual(queue.count, 107)
    let second = TrackPages(count: queue.count, requested: 1)
    XCTAssertEqual(queue[second.visible.lowerBound].id, "112")
    XCTAssertEqual(queue[second.visible.upperBound - 1].id, "14")
    XCTAssertEqual(queue[second.visible.upperBound].id, "12")
    for row in queue.indices {
      let index = TrackPages.page(containing: row)
      XCTAssertTrue(TrackPages(count: queue.count, requested: index).visible.contains(row))
    }
  }

  func testSortingAndFilteringPreserveUnderlyingOrder() {
    let data = CollectionData(likes: [rows[1], rows[2]], playCounts: ["b": 5, "c": 3])
    var order = TrackOrder()
    func result(_ scope: TrackFilter = .all, term: String = "") -> [String] {
      order.rows(
        rows, term: term, filter: scope, data: data, downloaded: ["b", "c"]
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
    XCTAssertEqual(result(.liked, term: "  Ana "), ["c"])
    XCTAssertEqual(result(.downloaded, term: "TRACK"), ["b"])
    XCTAssertEqual(result(.downloaded, term: "autumn"), ["b", "c"])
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
