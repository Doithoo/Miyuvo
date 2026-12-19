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
