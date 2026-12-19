import XCTest

@testable import Miyuvo

final class ExperienceTests: XCTestCase {
  func track(_ source: String, _ title: String = "晴天", _ duration: Double = 269) -> Song {
    Song(
      id: source + title, name: title, artist: "周杰伦", album: "叶惠美", art: "", duration: duration,
      url: nil, source: source, meta: "{}")
  }
  func testRecordingGroupsAndChoices() {
    let a = track("wy")
    let b = track("tx")
    let c = track("kg", "晴天 (Live)")
    let d = track("kw", "晴天", 275)
    var cover = track("au", "晴天 (原唱 周杰伦)")
    cover.artist = "翻唱"
    var results = SearchHits()
    results.raw = [cover, a, b, c, d, a]
    results.rebuild(query: "晴天", preferred: [b.id], preserve: false)
    XCTAssertEqual(results.songs.count, 4)
    XCTAssertEqual(results.songs.first, b)
    XCTAssertEqual(results.sources[b.id], [a, b])
    results.choices = [a.id: a.id, b.id: a.id]
    results.rebuild(query: "晴天", preferred: [b.id], preserve: true)
    XCTAssertEqual(results.songs.first, a)
    var unknown = a
    unknown.album = ""
    XCTAssertFalse(Recording.same(unknown, b))
  }
  func testLocalScopes() {
    let song = track("wy")
    let library = CollectionData(likes: [song], lists: [Playlist(name: "青春", songs: [song])])
    for (mode, term) in [
      (LocalScope.artist, "zjl"), (.song, "qingtian"), (.album, "葉惠美"), (.list, "青春"),
    ] {
      XCTAssertEqual(mode.results(term, collection: library, downloads: [], files: []), [song])
    }
    XCTAssertTrue(
      LocalScope.artist.results("晴天", collection: library, downloads: [], files: []).isEmpty)
  }
  func testWordCuesAndPlainExport() {
    let line = Line.parse("[offset:100]\n[00:01]<00:01>山<00:02.50>河\n[00:01]River").first
    XCTAssertEqual(line?.text, "山河\nRiver")
    XCTAssertEqual(line?.cues.map(\.time), [0.9, 2.4])
    XCTAssertEqual(Line.parse("[00:01]I <3").first?.original, "I <3")
  }
  func testCalendarAndDiscovery() {
    let a = track("wy")
    let b = track("kw", "夏天")
    let data = CollectionData(likes: [a, b], recent: [a])
    let now = Date()
    let month = ListeningMonth(
      date: now,
      all: [
        Listen(date: now, song: a), Listen(date: now, song: b), Listen(date: now, song: a),
        Listen(date: Date(timeIntervalSince1970: 0), song: b),
      ])
    XCTAssertEqual(month.top, a)
    XCTAssertEqual(month.events.count, 3)
    XCTAssertEqual(month.days.count, 1)
    XCTAssertTrue(data.selected(.rediscover, downloads: []).isEmpty)
    var history = data
    history.listens = [Listen(date: now.addingTimeInterval(-40 * 86400), song: b)]
    XCTAssertEqual(history.selected(.rediscover, downloads: []), [b])
    XCTAssertEqual(
      data.selected(.daily, downloads: [], day: now), data.selected(.daily, downloads: [], day: now)
    )
    XCTAssertEqual(HomePart.ordered("热门榜单,未知,热门榜单,继续收听"), [.charts, .listening])
  }
  @MainActor func testShufflePreviewAndUndo() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let lib = Library(root: root)
    let player = Player(lib, system: false)
    defer { player.shutdown() }
    player.loop = .off
    player.shuffle = true
    player.queue = Array(Catalog.stations.prefix(5))
    let positions = player.nextPositions
    XCTAssertEqual(Set(positions).count, 4)
    let last = player.queue[positions[3]]
    player.reorder(positions[3], before: positions[0])
    XCTAssertEqual(player.queue[positions[0]], last)
    XCTAssertEqual(player.advance(automatic: true), positions[0])
    player.onlyCurrent()
    XCTAssertEqual(player.queue.count, 1)
    XCTAssertEqual(player.previousQueue?.songs.count, 5)
    lib.wide = true
    lib.go(.likes)
    lib.toggleQueue()
    XCTAssertTrue(lib.queuePanel)
    XCTAssertEqual(lib.page, .likes)
    lib.data.lists = [Playlist(name: "My Music")]
    lib.data.lists.removeAll()
    lib.restoreLists()
    XCTAssertEqual(lib.data.lists.first?.name, "My Music")
  }
  @MainActor func testJobsArchiveAndJournalRoundTrip() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let song = track("wy")
    let lib = Library(root: root)
    lib.downloads.enqueue([song])
    lib.downloads.pauseAll()
    lib.bookmark(song, time: 42, text: "我的歌词")
    lib.bookmark(song, time: 42, text: "我的歌词")
    lib.record(song)
    lib.flush()
    let reopened = Library(root: root)
    XCTAssertEqual(reopened.downloads.jobs.first?.paused, true)
    XCTAssertEqual(reopened.data.moments?.count, 1)
    XCTAssertEqual(reopened.data.listens?.count, 1)
    let archive = LibraryArchive(collection: reopened.data)
    let merged = archive.merging(into: reopened.data)
    XCTAssertEqual(merged.moments?.count, 1)
    XCTAssertEqual(merged.listens?.count, 1)
    reopened.downloads.cancel(song.id)
    XCTAssertTrue(Library(root: root).downloads.jobs.isEmpty)
  }
  @MainActor func testPlatformReturn() async {
    let feed = Discovery()
    feed.select(.wy)
    feed.selectTopic(2)
    feed.lastCard[.browse] = "p42"
    feed.select(.kw)
    feed.selectTopic(1)
    feed.select(.wy)
    XCTAssertEqual(feed.topic, 2)
    XCTAssertEqual(feed.lastCard[.browse], "p42")
  }
  func testLargeShuffleMatchesRestoredPreview() throws {
    var order = PlaybackOrder()
    var cursor = 0
    let total = 10_000
    for _ in 0..<100 {
      cursor = try XCTUnwrap(order.next(from: cursor, count: total, shuffle: true, wrap: false))
    }
    var copy = try JSONDecoder().decode(PlaybackOrder.self, from: JSONEncoder().encode(order))
    var seen = Set([cursor])
    for _ in 0..<100 {
      let expected = try XCTUnwrap(
        copy.next(from: cursor, count: total, shuffle: true, wrap: false))
      XCTAssertEqual(order.next(from: cursor, count: total, shuffle: true, wrap: false), expected)
      XCTAssertTrue(seen.insert(expected).inserted)
      cursor = expected
    }
  }

  func testLargeLibrary() {
    var data = CollectionData()
    data.local = (0..<10000).map { i in
      var song = track("local", "晨光" + String(i))
      song.meta = nil
      return song
    }
    let start = Date()
    let results = data.selected(.daily, downloads: [])
    let elapsed = Date().timeIntervalSince(start)
    XCTAssertEqual(results.count, 30)
    XCTAssertEqual(Set(results.map(\.id)).count, 30)
    print("Daily selection, 10000 tracks, seconds", elapsed)
  }
  func testPreviewRequestsNoSecondPage() async throws {
    var calls = 0
    let result = try await Catalog.loadShelf(Shelf.highlights(.kw)[0], preview: true) { _, params in
      calls += 1
      XCTAssertEqual(params["rn"], "3")
      return Data(
        #"{"num":"300","musiclist":[{"id":"12","name":"Hello","artist":"Test","song_duration":"198"}]}"#
          .utf8)
    }
    XCTAssertEqual(calls, 1)
    XCTAssertEqual(result.total, 300)
  }
}
