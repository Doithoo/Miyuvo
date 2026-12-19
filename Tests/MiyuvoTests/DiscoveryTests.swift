import XCTest

@testable import Miyuvo

final class DiscoveryTests: XCTestCase {
  func testShelves() throws {
    let fixture = Data(
      #"{"playlists":[{"id":123,"name":"First","trackCount":15,"creator":{"nickname":"DJ"},"coverImgUrl":"http://p1.music.126.net/x.jpg"},{"id":123,"name":"Duplicate"},{"id":"../","name":"Bad"},{"name":"Missing"}]}"#
        .utf8)
    let items = try Catalog.shelves(fixture, source: .wy)
    XCTAssertEqual(items.count, 1)
    XCTAssertEqual(items.first?.id, "shelf:wy:123")
    XCTAssertEqual(items.first?.subtitle, "DJ")
    XCTAssertEqual(items.first?.count, 15)
    XCTAssertEqual(items.first?.art, "https://p1.music.126.net/x.jpg?param=400y400")
    let other = Data(
      #"{"data":[{"id":"abc","playlist_name":"Mix","is_stream_gated":true},{"id":"def","playlist_name":"Public","user":{"name":"DJ"}}]}"#
        .utf8)
    XCTAssertEqual(try Catalog.shelves(other, source: .audius).map(\.title), ["Public"])
    XCTAssertThrowsError(try Catalog.shelves(Data("{}".utf8), source: .wy))
    XCTAssertEqual(Catalog.coverURL("file:///private/example"), "mist")
  }

  func testPlaylistPaginationMetadata() throws {
    let first = try Catalog.shelfPage(
      Data(#"{"playlists":[{"id":"one","name":"One"}],"total":"678","more":true}"#.utf8),
      source: .wy, page: 0)
    XCTAssertEqual(first.items.count, 1)
    XCTAssertEqual(first.totalPages, 29)
    XCTAssertTrue(first.hasMore)

    let final = try Catalog.shelfPage(
      Data(#"{"playlists":[{"id":"last","name":"Last"}],"total":"678","more":false}"#.utf8),
      source: .wy, page: 28)
    XCTAssertEqual(final.totalPages, 29)
    XCTAssertFalse(final.hasMore)

    let audius = try Catalog.shelfPage(
      Data(#"{"data":[{"id":"first","playlist_name":"Public"}]}"#.utf8),
      source: .audius, page: 0)
    XCTAssertEqual(audius.totalPages, 1)
    XCTAssertEqual(audius.items.count, 1)
    XCTAssertFalse(audius.hasMore)
  }

  func testLookaheadIsNotDisplayedOrCountedAsAnotherPageAfterFiltering() throws {
    let rows: [Fields] = (0...24).map { ["id": $0, "playlist_name": "Mix", "is_private": $0 == 2] }
    let page = try Catalog.shelfPage(
      JSONSerialization.data(withJSONObject: ["data": rows]),
      source: .audius, page: 0)
    XCTAssertNil(page.totalPages)
    XCTAssertTrue(page.hasMore)
    XCTAssertEqual(page.items.count, 23)
    XCTAssertEqual(page.items.last?.key, "23")
    let last = try Catalog.shelfPage(
      JSONSerialization.data(withJSONObject: ["data": Array(rows.dropLast())]),
      source: .audius, page: 1)
    XCTAssertFalse(last.hasMore)
    XCTAssertEqual(last.totalPages, 2)
    let exact = PlaylistPage(items: [], rawCount: 24, page: 1, total: 48, more: false)
    XCTAssertFalse(exact.hasMore)
    XCTAssertEqual(exact.totalPages, 2)
  }

  func testChartListIsNotPaginated() throws {
    let charts = (0..<35).map { ["id": String($0), "name": "Chart"] }
    let data = try JSONSerialization.data(withJSONObject: ["list": charts])
    XCTAssertEqual(try Catalog.shelves(data, source: .wy, chart: true).count, 35)
  }

  @MainActor func testBrowseNavigationOnline() async throws {
    guard ProcessInfo.processInfo.environment["MIYUVO_ONLINE_TEST"] != nil else {
      throw XCTSkip("Online")
    }
    let feed = Discovery()
    await feed.loadLists(home: false)
    let total = try XCTUnwrap(feed.playlistPage?.totalPages)
    XCTAssertTrue(feed.pageDescription.contains("共 \(total) 页"))
    feed.turnPage(-1)
    XCTAssertEqual(feed.page, 0)
    feed.turnPage(1)
    XCTAssertEqual(feed.page, 1)
    XCTAssertNil(feed.playlistPage)
    feed.turnPage(1)
    XCTAssertEqual(feed.page, 1)
    feed.selectTopic(14)
    XCTAssertEqual(feed.page, 0)
    XCTAssertEqual(feed.topic, 14)
    await feed.loadLists(home: false)
    XCTAssertNotNil(feed.playlistPage?.totalPages)
    feed.select(.audius)
    XCTAssertEqual(feed.topic, 0)
    XCTAssertNil(feed.playlistPage)
  }

  private let card = Shelf(
    source: .wy, key: "234", title: "Mix", subtitle: "", art: "pool", chart: false, count: 24)

  private func song(_ id: Int) -> Fields {
    [
      "name": "Track \(id)", "id": id, "artists": [["name": "A"]], "album": ["name": "LP"],
      "duration": 60000,
    ]
  }

  private func detail(_ count: Int) throws -> Data {
    let rows: [Fields] = (1...10).reversed().map {
      ["id": $0, "name": "Track \($0)", "ar": [["name": "A"]], "al": ["name": "LP"], "dt": 60000]
    }
    let playlist: Fields = [
      "tracks": rows, "trackCount": count, "trackIds": (1...count).map { ["id": $0] },
    ]
    return try JSONSerialization.data(withJSONObject: ["playlist": playlist])
  }

  func testPlaylistLoadsOnlyMissingTracksAndRestoresOrder() async throws {
    for count in [10, 24, 168] {
      var batches = [[Int]]()
      let result = try await Catalog.loadShelf(card) { url, params in
        if url.hasSuffix("/playlist/detail") { return try self.detail(count) }
        XCTAssertTrue(url.hasSuffix("/song/detail"))
        let ids = try JSONDecoder().decode(
          [Int].self, from: Data(try XCTUnwrap(params["ids"]).utf8))
        XCTAssertLessThanOrEqual(ids.count, 100)
        batches.append(ids)
        let rows = ids.reversed().map(self.song) + [self.song(999), self.song(11)]
        return try JSONSerialization.data(withJSONObject: ["songs": rows])
      }
      XCTAssertEqual(batches.flatMap { $0 }, Array((1...count).dropFirst(10)))
      XCTAssertEqual(result.total, count)
      XCTAssertEqual(result.songs.map(\.id), (1...count).map { "wy:\($0)" })
      XCTAssertTrue(
        result.songs.allSatisfy {
          $0.duration == 60 && $0.artist == "A" && $0.album == "LP" && $0.needsSource
        })
    }
  }

  func testPlaylistKeepsLoadedTracksOnBatchFailureAndCanRetry() async throws {
    var offline = true
    func fetch(_ url: String, _ params: [String: String]) async throws -> Data {
      if url.hasSuffix("/playlist/detail") { return try detail(24) }
      if offline { throw URLError(.timedOut) }
      return try JSONSerialization.data(withJSONObject: ["songs": (11...24).map(song)])
    }
    let partial = try await Catalog.loadShelf(card, fetch: fetch)
    XCTAssertEqual(partial.songs.count, 10)
    XCTAssertEqual(partial.total, 24)
    offline = false
    let full = try await Catalog.loadShelf(card, fetch: fetch)
    XCTAssertEqual(full.songs.count, 24)
    XCTAssertEqual(TrackOrder.summary(full.songs, total: full.total), "24 首  ·  24:00")
  }

  func testLegacyPlaylistKeepsAdvertisedTotal() async throws {
    let result = try await Catalog.loadShelf(card) { url, _ in
      if url.contains("/v6/") { return Data("{}".utf8) }
      let legacy: Fields = ["trackCount": 10, "tracks": (1...10).map(self.song)]
      return try JSONSerialization.data(withJSONObject: ["result": legacy])
    }
    XCTAssertEqual(result.songs.count, 10)
    XCTAssertEqual(result.total, 24)
  }

  func testCancelledPlaylistDoesNotPublishPreview() async throws {
    do {
      _ = try await Catalog.loadShelf(card) { url, _ in
        if url.hasSuffix("/playlist/detail") { return try self.detail(24) }
        throw CancellationError()
      }
      XCTFail("Cancelled load returned a partial playlist")
    } catch is CancellationError {}
  }

  func testTrackCompatibility() throws {
    let result = Catalog.neteaseSongs([
      [
        "name": "Example", "id": 456, "artists": [["name": "A"], ["name": "B"]],
        "album": ["name": "Demo", "id": 50], "duration": 182500,
      ], [:],
    ])
    let song = try XCTUnwrap(result.first)
    XCTAssertEqual(result.count, 1)
    XCTAssertEqual(song.id, "wy:456")
    XCTAssertEqual(song.artist, "A、B")
    XCTAssertEqual(song.duration, 182.5)
    XCTAssertTrue(song.needsSource)
    let meta = try JSONSerialization.jsonObject(with: Data((song.meta ?? "").utf8)) as? Fields
    XCTAssertEqual(meta?.str("songmid"), "456")
  }

  @MainActor func testCompletingSavedPreviewPreservesUserEdits() {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let lib = Library(root: root)
    let songs = Catalog.stations
    lib.saveShelf(card, songs: [songs[1], songs[0]])
    lib.data.lists[0].name = "My Mix"
    XCTAssertEqual(lib.missingFromSavedShelf(card, songs: songs), Array(songs.dropFirst(2)))
    lib.completeSavedShelf(card, songs: songs)
    lib.completeSavedShelf(card, songs: songs)
    XCTAssertEqual(lib.data.lists.count, 1)
    XCTAssertEqual(lib.data.lists[0].name, "My Mix")
    XCTAssertEqual(lib.data.lists[0].songs, [songs[1], songs[0]] + songs.dropFirst(2))
  }

  @MainActor func testNavigationAndSave() {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let lib = Library(root: root)
    let card = Shelf.highlights(.wy)[0]
    lib.go(.browse)
    lib.go(.shelf(card))
    lib.back()
    XCTAssertEqual(lib.page, .browse)
    lib.forward()
    XCTAssertEqual(lib.page, .shelf(card))
    lib.saveShelf(card, songs: Catalog.stations)
    lib.saveShelf(card, songs: [Catalog.stations[0]])
    XCTAssertEqual(lib.data.lists.count, 1)
    lib.flush()
    XCTAssertEqual(Library(root: root).data.lists.first?.songs, Catalog.stations)
    lib.back()
    lib.go(.charts)
    XCTAssertTrue(lib.future.isEmpty)
    let player = Player(lib, system: false)
    player.append(Array(Catalog.stations.prefix(2)))
    player.enqueue(Catalog.stations[3])
    player.append([Catalog.stations[4]])
    XCTAssertEqual(player.queue.map(\.id), [0, 3, 1, 4].map { Catalog.stations[$0].id })
    player.setSleep(minutes: 15)
    XCTAssertNotNil(player.sleepEnd)
    player.shutdown()
    XCTAssertNil(player.sleepEnd)
  }

  @MainActor func testChartPlaybackOnline() async throws {
    guard ProcessInfo.processInfo.environment["MIYUVO_ONLINE_TEST"] != nil else {
      throw XCTSkip("Online")
    }
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let lib = Library(root: root)
    let player = Player(lib, system: false)
    defer { player.shutdown() }
    let songs = try await Catalog.tracks(Shelf.highlights(.audius)[0])
    player.play(songs)
    for _ in 0..<60 {
      try await Task.sleep(for: .milliseconds(500))
      if lib.notice != nil || player.progress.elapsed > 0.6 { break }
    }
    XCTAssertGreaterThan(player.progress.elapsed, 0.6, lib.notice ?? "No playback")
    XCTAssertEqual(lib.data.recent.first?.id, songs.first?.id)
  }

  func testDiscoveryPeriodsOnline() async throws {
    guard ProcessInfo.processInfo.environment["MIYUVO_ONLINE_TEST"] != nil else {
      throw XCTSkip("Online")
    }
    for topic in ShelfSource.audius.topics.indices {
      let items = try await Catalog.collections(.audius, topic: topic, page: 0).items
      XCTAssertFalse(items.isEmpty, ShelfSource.audius.topics[topic])
    }
    for source in ShelfSource.allCases {
      for item in Shelf.highlights(source).dropFirst() {
        let tracks = try await Catalog.tracks(item)
        XCTAssertFalse(tracks.isEmpty, item.title)
      }
    }
  }

  func testDiscoveryOnline() async throws {
    guard ProcessInfo.processInfo.environment["MIYUVO_ONLINE_TEST"] != nil else {
      throw XCTSkip("Online")
    }
    for source in ShelfSource.allCases {
      let lists = try await Catalog.collections(source, topic: 0, page: 0).items
      let first = try XCTUnwrap(lists.first)
      let tracks = try await Catalog.tracks(first)
      let charts = try await Catalog.charts(source)
      let top = try await Catalog.tracks(Shelf.highlights(source)[0])
      let second = try await Catalog.collections(source, topic: 0, page: 1).items
      print(
        "Discovery", source.rawValue, lists.count, tracks.count, charts.count, top.count,
        second.count)
      XCTAssertFalse(top.isEmpty)
      XCTAssertFalse(charts.isEmpty)
      XCTAssertFalse(tracks.isEmpty)
      XCTAssertTrue(
        tracks.allSatisfy { source != .audius ? $0.needsSource : $0.url?.scheme == "https" })
      if !second.isEmpty { XCTAssertNotEqual(lists.first?.id, second.first?.id) }
    }
  }
}
