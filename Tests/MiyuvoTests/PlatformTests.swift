import XCTest

@testable import Miyuvo

final class PlatformTests: XCTestCase {
  func testNewPlatformsOnline() async throws {
    guard ProcessInfo.processInfo.environment["MIYUVO_ONLINE_TEST"] != nil else {
      throw XCTSkip("Online")
    }
    for source in [ShelfSource.kw, .kg, .tx] {
      let page = try await Catalog.collections(source, topic: 1, page: 0)
      let shelf = try XCTUnwrap(page.items.first)
      let details = try await Catalog.loadShelf(shelf)
      print(source, shelf.title, details.songs.count, details.total)
      XCTAssertFalse(details.songs.isEmpty)
      XCTAssertTrue(details.songs.allSatisfy { $0.source == source.key && $0.needsSource })
      let charts = try await Catalog.charts(source)
      let extra = try XCTUnwrap(charts.first)
      let extraSongs = try await Catalog.tracks(extra)
      XCTAssertFalse(extraSongs.isEmpty)
      print(source, extra.title, extraSongs.count)
      let chart = try XCTUnwrap(Shelf.highlights(source).first)
      let ranking = try await Catalog.loadShelf(chart)
      print(source, chart.title, ranking.songs.count, ranking.total)
      XCTAssertGreaterThan(ranking.songs.count, 50)
      XCTAssertGreaterThan(ranking.songs[0].duration, 0)
    }
    let songs = try await Catalog.search("晴天", in: .all)
    print("Combined", Dictionary(grouping: songs, by: \.source).mapValues(\.count))
    for key in ["wy", "kw", "tx", "kg"] { XCTAssertTrue(songs.contains { $0.source == key }, key) }
  }
}

extension PlatformTests {
  func testChartsHaveSeparateIDsAndDeduplicateRows() throws {
    let chart = Shelf.highlights(.kg)[0]
    let list = Shelf(
      source: .kg, key: chart.key, title: "Playlist", subtitle: "", art: "", chart: false)
    XCTAssertNotEqual(chart.id, list.id)
    XCTAssertEqual(Shelf.highlights(.wy)[0].id, "shelf:wy:3778678")
    XCTAssertEqual(Shelf.highlights(.audius)[0].id, "shelf:au:time:week")
    let bytes = Data(
      #"{"data":{"total":49,"info":[{"specialid":8,"specialname":"Test","imgurl":"http://imge.kugou.com/a/{size}/b.jpg"},{"specialid":8,"specialname":"Duplicate"},{"specialid":"../","specialname":"Bad"}]}}"#
        .utf8)
    let page = try Catalog.shelfPage(bytes, source: .kg, page: 1)
    XCTAssertEqual(page.items.map(\.id), ["shelf:kg:8"])
    XCTAssertEqual(page.items.first?.art, "https://imge.kugou.com/a/400/b.jpg")
    XCTAssertEqual(page.totalPages, 3)
    XCTAssertTrue(page.hasMore)
    XCTAssertThrowsError(try PlatformCatalog.lists(.kw, topic: -1, page: 0))
    XCTAssertThrowsError(try PlatformCatalog.lists(.tx, topic: 0, page: Int.max))
  }

  func testIncompleteChartCanRetryWithoutRepeatingPages() async throws {
    var calls = [String]()
    let result = try await Catalog.loadShelf(Shelf.highlights(.kw)[0]) { _, params in
      calls.append(params["pn"] ?? "")
      return Data(
        #"{"num":"300","musiclist":[{"id":"12","name":"A &amp; B","artist":"Test","duration":"2","song_duration":"198"}]}"#
          .utf8)
    }
    XCTAssertEqual(calls, ["0", "1"])
    XCTAssertEqual(result.total, 300)
    XCTAssertEqual(result.songs.count, 1)
    XCTAssertEqual(result.songs.first?.name, "A & B")
    XCTAssertEqual(result.songs.first?.duration, 198)
  }

  func testQQPageOffsetsAndScriptMetadata() async throws {
    var offsets = [String]()
    let result = try await Catalog.loadShelf(Shelf.highlights(.tx)[0]) { _, params in
      offsets.append(params["song_begin"] ?? "")
      let row: Fields = [
        "songid": offsets.count, "songmid": "testMid", "songname": "Title", "strMediaMid": "media",
        "singer": [["name": "Test"]], "interval": 180,
      ]
      return try JSONSerialization.data(
        withJSONObject: ["songlist": [["data": row]], "total_song_num": 2] as Fields)
    }
    XCTAssertEqual(offsets, ["0", "1"])
    XCTAssertEqual(result.songs.map(\.id), ["tx:1", "tx:2"])
    let song = try XCTUnwrap(result.songs.first)
    let fixture = Script(
      id: "test", name: "fixture",
      script: """
          lx.on('request', async ({info}) => 'https://example.org/' + info.musicInfo.songmid + '/' + info.musicInfo.strMediaMid);
          lx.send('inited',{sources:{tx:{qualitys:['128k'],actions:['musicUrl']}}});
        """)
    let url = try await Resolution(source: fixture, song: song, quality: "128k").resolve()
    XCTAssertEqual(url.absoluteString, "https://example.org/testMid/media")
    XCTAssertEqual(SharedTrack(song)?.song.id, song.id)
  }

  func testKugouQualityMetadataAndDuration() async throws {
    let result = try await Catalog.loadShelf(Shelf.highlights(.kg)[0]) { _, _ in
      Data(
        #"{"data":{"total":1,"info":[{"hash":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","320hash":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","audio_id":21,"filename":"Artist - My - Song","duration":202}]}}"#
          .utf8)
    }
    let song = try XCTUnwrap(result.songs.first)
    XCTAssertEqual(song.name, "My - Song")
    XCTAssertEqual(song.artist, "Artist")
    XCTAssertEqual(song.duration, 202)
    XCTAssertEqual(song.id, "kg:" + String(repeating: "A", count: 32))
    let fixture = Script(
      id: "test", name: "fixture",
      script: """
          lx.on('request', async ({info}) => 'https://example.org/' + info.musicInfo._types[info.type].hash);
          lx.send('inited',{sources:{kg:{qualitys:['320k','128k'],actions:['musicUrl']}}});
        """)
    let url = try await Resolution(source: fixture, song: song, quality: "320k").resolve()
    XCTAssertEqual(url.lastPathComponent, String(repeating: "B", count: 32))
  }

  func testCombinedSearchInterleavesSuccessfulCatalogs() async throws {
    let rows = try await Catalog.combinedSearch { provider in
      switch provider {
      case .wy: return [Catalog.stations[0], Catalog.stations[1]]
      case .kg: return [Catalog.stations[2], Catalog.stations[2]]
      case .library, .all:
        XCTFail("Unexpected search scope")
        return []
      default: throw URLError(.timedOut)
      }
    }
    XCTAssertEqual(rows.map(\.id), [0, 2, 1].map { Catalog.stations[$0].id })
    do {
      _ = try await Catalog.combinedSearch { _ in throw URLError(.timedOut) }
      XCTFail("Expected a catalog error")
    } catch is Problem {}
  }
}

extension PlatformTests {
  func testPlatformTopicsOnline() async throws {
    guard ProcessInfo.processInfo.environment["MIYUVO_ONLINE_TEST"] != nil else {
      throw XCTSkip("Online")
    }
    for source in [ShelfSource.kw, .kg, .tx] {
      for index in source.topics.indices {
        let page = try await Catalog.collections(source, topic: index, page: 0)
        XCTAssertFalse(page.items.isEmpty, source.rawValue + " " + source.topics[index])
        XCTAssertTrue(page.items.allSatisfy { $0.source == source && !$0.chart })
      }
    }
  }
}
