import XCTest

@testable import Miyuvo

final class LibraryToolTests: XCTestCase {
  @MainActor func testRestoreSnapshotAndMerge() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let lib = Library(root: dir)
    lib.data.likes = [Catalog.stations[1]]
    let original = lib.data.likes
    let archive = LibraryArchive(
      collection: CollectionData(
        likes: [Catalog.stations[2]], lists: [Playlist(name: "Test", songs: original)]))
    let url = dir.appending(path: "export.json")
    try archive.write(url)
    try lib.restore(LibraryArchive.read(url), replace: false)
    XCTAssertEqual(lib.data.likes.count, 2)
    XCTAssertEqual(lib.data.lists.count, 1)
    let snapshot = try XCTUnwrap(
      FileManager.default.contentsOfDirectory(at: lib.snapshots, includingPropertiesForKeys: nil)
        .first)
    try lib.restore(LibraryArchive.read(snapshot), replace: true)
    XCTAssertEqual(lib.data.likes, original)
    lib.flush()
    XCTAssertEqual(Library(root: dir).data.likes, original)
    try Data("bad".utf8).write(to: url)
    XCTAssertThrowsError(try LibraryArchive.read(url))
  }
  @MainActor func testSearchHistory() async {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let lib = Library(root: dir)
    lib.openLink(URL(string: "miyuvo://show/downloads")!)
    XCTAssertEqual(lib.page, .downloads)
    lib.openLink(URL(string: "miyuvo://search?q=Morning%20Light")!)
    XCTAssertEqual(lib.query, "Morning Light")
    XCTAssertEqual(lib.page, .downloads)
    lib.openLink(URL(string: "miyuvo://play?q=Bad")!)
    XCTAssertEqual(lib.page, .downloads)
    lib.rememberSearch = true
    for i in 0...15 {
      lib.query = "M \(i)"
      lib.search()
    }
    lib.query = "M 7"
    lib.search()
    XCTAssertEqual(lib.history.count, 12)
    XCTAssertEqual(lib.history.first, "M 7")
    lib.rememberSearch = false
    XCTAssertTrue(lib.history.isEmpty)
  }
}

extension LibraryToolTests {
  @MainActor func testSearchHistoryMatchingAndRemoval() throws {
    let suite = "MiyuvoTests." + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let dir = FileManager.default.temporaryDirectory.appending(path: suite)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: dir)
    }
    let lib = Library(root: dir, searchDefaults: defaults)
    lib.rememberSearch = true
    lib.provider = .library
    for query in ["A  Little Blue", "周杰伦", "夜曲", "夜空", " a little Ｂlue "] {
      lib.query = query
      lib.search()
    }
    let page = lib.page
    lib.query = "  夜 "
    XCTAssertEqual(lib.recentSearches(matching: ""), ["a little Ｂlue", "夜空", "夜曲", "周杰伦"])
    XCTAssertEqual(lib.recentSearches(matching: lib.query), ["夜空", "夜曲"])
    XCTAssertEqual(lib.recentSearches(matching: "BLUE"), ["a little Ｂlue"])
    XCTAssertEqual(lib.recentSearches(matching: "周杰倫"), ["周杰伦"])
    XCTAssertEqual(lib.recentSearches(matching: "zjl"), ["周杰伦"])
    XCTAssertTrue(lib.recentSearches(matching: "未保存").isEmpty)
    lib.removeSearch("夜空")
    XCTAssertEqual(lib.query, "  夜 ")
    XCTAssertEqual(lib.page, page)
    let restored = Library(root: dir, searchDefaults: defaults)
    XCTAssertEqual(restored.history, ["a little Ｂlue", "夜曲", "周杰伦"])
    restored.clearSearchHistory()
    XCTAssertTrue(restored.rememberSearch)
    XCTAssertTrue(Library(root: dir, searchDefaults: defaults).history.isEmpty)
  }

  @MainActor func testSearchAndBrowsePreferencesRemainIndependent() async throws {
    let suite = "MiyuvoTests." + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let dir = FileManager.default.temporaryDirectory.appending(path: suite)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: dir)
    }
    defaults.set("酷我", forKey: "catalog")
    defaults.set("网易云", forKey: "shelfSource")
    let lib = Library(root: dir, searchDefaults: defaults)
    XCTAssertEqual(Provider.allCases, [.all, .wy, .kw, .tx, .kg, .audius, .library])
    XCTAssertEqual(lib.provider, .kw)
    XCTAssertEqual(lib.browseSource, .wy)
    lib.go(.browse)
    lib.discovery.selectTopic(5)
    lib.query = "  Morning Light  "
    lib.provider = .library
    XCTAssertEqual(lib.discovery.topic, 5)
    XCTAssertEqual(lib.page, .browse)
    lib.browseSource = .audius
    XCTAssertEqual(lib.discovery.topic, 0)
    XCTAssertEqual(lib.query, "  Morning Light  ")
    XCTAssertEqual(lib.provider, .library)
    XCTAssertTrue(lib.history.isEmpty)
    lib.search()
    XCTAssertEqual(lib.page, .search("Morning Light", .library))
    XCTAssertTrue(lib.history.isEmpty)
    lib.go(.shelf(Shelf.highlights(.wy)[0]))
    XCTAssertEqual(lib.browseSource, .audius)
    let restored = Library(root: dir, searchDefaults: defaults)
    XCTAssertEqual(restored.provider, .library)
    XCTAssertEqual(restored.browseSource, .audius)
  }

  @MainActor func testSearchClearsOnlyAfterSubmissionAndRespectsHistorySetting() async throws {
    let suite = "MiyuvoTests." + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let dir = FileManager.default.temporaryDirectory.appending(path: suite)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: dir)
    }
    defaults.set(true, forKey: "clearSearch")
    let lib = Library(root: dir, searchDefaults: defaults)
    lib.rememberSearch = true
    let original = lib.page
    lib.query = "  "
    lib.search()
    XCTAssertEqual(lib.page, original)
    XCTAssertTrue(lib.history.isEmpty)
    lib.query = " 夜曲 "
    lib.provider = .kw
    XCTAssertEqual(lib.searchTerm, "夜曲")
    lib.search()
    XCTAssertEqual(lib.page, .search("夜曲", .kw))
    XCTAssertEqual(lib.query, "")
    let restored = Library(root: dir, searchDefaults: defaults)
    XCTAssertEqual(restored.history, ["夜曲"])
    restored.rememberSearch = false
    XCTAssertTrue(Library(root: dir, searchDefaults: defaults).history.isEmpty)
    XCTAssertEqual(defaults.stringArray(forKey: "searchHistory"), [])
  }
}
