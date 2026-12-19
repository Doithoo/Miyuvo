import XCTest

@testable import Miyuvo

final class ResolutionTests: XCTestCase {
  let song = LX.song(
    source: "mg", name: "Song", artist: "Artist", duration: 148, meta: ["songId": "123"])
  let other = LX.song(
    source: "kw", name: "Song", artist: "Artist", duration: 149, meta: ["songId": "999"])
  let script = Script(id: "a", name: "Demo", script: "")
  let audio = "https://example.org/track.mp3"

  private func reply(_ type: String, url: String? = nil, statuses: [Int] = []) -> Resolution.Reply {
    .init(
      url: url, platforms: ["mg", "kw"], quality: type, standard: type == "320k",
      statuses: statuses, networkFailed: false)
  }

  func testDesktopConsoleAndQualityNegotiation() async throws {
    let fixture = Script(
      id: "b", name: "Desktop",
      script: """
        lx.on('request', async ({info}) => {
          console.group('request'); console.debug(info.type); console.groupEnd();
          if (info.type === '320k') throw new Error('quality unavailable');
          return 'https://example.org/' + info.type;
        });
        lx.send('inited',{sources:{mg:{qualitys:['128k','320k'],actions:['musicUrl']}}});
        """)
    let stream = try await Resolution(source: fixture, song: song, quality: "320k").stream()
    XCTAssertEqual(stream.url.lastPathComponent, "128k")
    XCTAssertNil(stream.retry)
    let limited = LX.song(
      source: "mg", name: "Single", artist: "Artist", duration: 120,
      meta: ["songId": "345", "qualitys": [["type": "128k"]]])
    var single = fixture
    single.script = single.script.replacingOccurrences(
      of: "throw new Error('quality unavailable')",
      with: "throw new TypeError()")
    let url = try await Resolution(source: single, song: limited, quality: "320k").resolve()
    XCTAssertEqual(url.lastPathComponent, "128k")
  }

  func testFailedPlatformAndEarlyMediaFailure() async throws {
    var calls = [String]()
    let resolver = Resolution(source: script, song: song, quality: "320k")
    let first = try await resolver.stream { candidate, type in
      calls.append(candidate.source + type)
      return self.reply(type, url: self.audio)
    } search: { _, _ in
      XCTFail("Premature search")
      return []
    }
    let retry = try XCTUnwrap(first.retry)
    let last = try await retry.stream { candidate, type in
      calls.append(candidate.source + type)
      return self.reply(type, url: candidate == self.song ? self.audio : self.audio + "?other")
    } search: { _, provider in
      XCTAssertEqual(provider, .kw)
      return [self.other]
    }
    XCTAssertEqual(calls, ["mg320k", "mg128k", "kw128k"])
    XCTAssertNil(last.retry)
    XCTAssertTrue(last.route.contains("酷我"))
    XCTAssertNotEqual(last.url, first.url)
  }

  func testMixedErrorsAndVersionSelection() async throws {
    var queries = 0
    var wrong = other
    wrong.artist = "Another"
    let stream = try await Resolution(source: script, song: song, quality: "128k").stream {
      candidate, type in
      if candidate.source == "mg" { return self.reply(type, statuses: [400, 404, 200]) }
      XCTAssertEqual(candidate, self.other)
      return self.reply(type, url: self.audio)
    } search: { _, _ in
      queries += 1
      return [wrong, self.other]
    }
    XCTAssertEqual(queries, 1)
    XCTAssertEqual(stream.url.absoluteString, audio)
    do {
      _ = try await Resolution(source: script, song: song, quality: "128k").stream { _, type in
        self.reply(type, statuses: [404, 200, 400])
      } search: { _, _ in
        [wrong]
      }
      XCTFail("Wrong artist")
    } catch {
      XCTAssertTrue(error.localizedDescription.contains("400、404"))
    }
  }

  func testNoForbiddenRetries() async throws {
    for statuses in [[429], [403], [407], [404]] {
      var requests = 0
      do {
        _ = try await Resolution(
          source: script, song: song, quality: "320k", matchCatalogs: statuses != [404]
        ).stream { _, type in
          requests += 1
          return self.reply(type, statuses: statuses)
        } search: { _, _ in
          XCTFail("Unexpected catalog search")
          return []
        }
        XCTFail("Missing error")
      } catch {
        XCTAssertTrue(error.localizedDescription.contains(String(statuses[0])))
        XCTAssertEqual(requests, statuses == [404] ? 2 : 1)
      }
    }
  }

  @MainActor func testDurationAndReimport() {
    XCTAssertFalse(Player.matchesDuration(158.6, expected: 148))
    XCTAssertFalse(Player.matchesDuration(30, expected: 180))
    XCTAssertTrue(Player.matchesDuration(149.2, expected: 148))
    XCTAssertTrue(Player.matchesDuration(.nan, expected: 148))
    var data = CollectionData()
    data.merge([Playlist(id: "lx:test", name: "List", songs: [song, other])])
    var refreshed = song
    refreshed.meta = "{\"songId\":\"123\",\"albumId\":\"456\"}"
    data.merge([Playlist(id: "lx:test", name: "List", songs: [refreshed])])
    XCTAssertEqual(data.lists[0].songs, [refreshed, other])
  }
}
