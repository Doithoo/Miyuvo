import XCTest

@testable import Miyuvo

final class SourceOriginTests: XCTestCase {
  private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  private var file: URL { root.appending(path: "山谷.js") }
  private let js = "// @name 山谷\nlx.send();"
  private let url = URL(string: "https://music.example/sources")!

  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: root.path) {
      try FileManager.default.removeItem(at: root)
    }
  }

  @MainActor func testFileIdentityPersistsAndDefaultRemovalPreservesFile() throws {
    let library = Library(root: root)
    try js.write(to: file, atomically: true, encoding: .utf8)
    XCTAssertEqual(try library.importSources(from: file), 1)
    XCTAssertEqual(try library.importSources(from: file), 0)
    let restored = Library(root: root)
    let source = try XCTUnwrap(restored.scripts.first)
    XCTAssertEqual(source.trashCandidate(in: restored.scripts), file)
    let attrs = try FileManager.default.attributesOfItem(
      atPath: root.appending(path: "Sources.json").path)
    XCTAssertEqual(attrs[.posixPermissions] as? Int, 0o600)
    try restored.removeSource(source)
    XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), js)
  }

  @MainActor func testTrashOnlyAfterCommitAndRecheck() throws {
    let library = Library(root: root)
    try js.write(to: file, atomically: true, encoding: .utf8)
    let source = try XCTUnwrap(LX.sources(at: file).first)
    try library.mergeSources([source])
    var other = source
    other.id = "shared"
    XCTAssertNil(source.trashCandidate(in: [source, other]))
    let moved = root.appending(path: "moved.js")
    try FileManager.default.moveItem(at: file, to: moved)
    XCTAssertNil(source.trashCandidate(in: library.scripts))
    try js.write(to: file, atomically: true, encoding: .utf8)
    XCTAssertThrowsError(try library.removeAndTrash(source) { _ in XCTFail("Replaced file") })
    try FileManager.default.removeItem(at: file)
    try FileManager.default.createSymbolicLink(at: file, withDestinationURL: moved)
    XCTAssertNil(source.trashCandidate(in: library.scripts))
    try FileManager.default.removeItem(at: file)
    try FileManager.default.moveItem(at: moved, to: file)
    let output = root.appending(path: "Sources.json")
    try FileManager.default.removeItem(at: output)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
    XCTAssertThrowsError(try library.removeAndTrash(source) { _ in XCTFail("Failed write") })
    XCTAssertEqual(library.scripts, [source])
    try FileManager.default.removeItem(at: output)
    try library.removeAndTrash(source) { url in
      XCTAssertTrue(Library(root: root).scripts.isEmpty)
      try FileManager.default.moveItem(at: url, to: moved)
    }
    XCTAssertEqual(try String(contentsOf: moved, encoding: .utf8), js)
  }

  @MainActor func testChangedFileAndTrashFailure() throws {
    let library = Library(root: root)
    try js.write(to: file, atomically: true, encoding: .utf8)
    let source = try XCTUnwrap(LX.sources(at: file).first)
    try library.mergeSources([source])
    library.activeID = source.id
    try (js + " // v2").write(to: file, atomically: false, encoding: .utf8)
    XCTAssertThrowsError(try library.removeAndTrash(source) { _ in XCTFail("Changed file") })
    XCTAssertEqual(library.active, source)
    XCTAssertEqual(try library.importSources(from: file), 1)
    XCTAssertNil(library.active)
    XCTAssertEqual(library.scripts.count, 1)
    XCTAssertThrowsError(
      try library.removeAndTrash(library.scripts[0]) { _ in throw Problem("Denied") }
    ) {
      XCTAssertTrue($0.localizedDescription.contains("已从 Miyuvo 移除"))
    }
    XCTAssertTrue(library.scripts.isEmpty)
    XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
  }

  @MainActor func testListCannotClaimFileAndLegacyProvenanceMustMatch() throws {
    let library = Library(root: root)
    try js.write(to: file, atomically: true, encoding: .utf8)
    let item = try XCTUnwrap(LX.sources(at: file).first)
    let list = root.appending(path: "user_api.json")
    let data = try JSONEncoder().encode(["userApis": [item]])
    try data.write(to: list)
    let legacy = try XCTUnwrap(LX.sourceList(data).first)
    XCTAssertNil(legacy.origin)
    try library.mergeSources([legacy])
    library.activeID = legacy.id
    try "another".write(to: file, atomically: true, encoding: .utf8)
    XCTAssertThrowsError(try library.confirmOrigin(for: legacy, file: file))
    try library.confirmOrigin(for: legacy, file: list)
    let loaded = try XCTUnwrap(library.active)
    XCTAssertEqual(loaded.origin, .list(path: list.path))
    XCTAssertNil(loaded.trashCandidate(in: library.scripts))
    XCTAssertThrowsError(try library.removeSource(legacy))
    try library.removeSource(loaded)
    XCTAssertEqual(try Data(contentsOf: list), data)
  }

  @MainActor func testMixedOriginsAndExistingDuplicates() throws {
    let library = Library(root: root)
    let a = Script(id: "one", name: "A", script: "gz_eJzT11dIzk9J5eUCAAtoAjE=")
    let b = Script(
      id: "two", name: "B", script: "\u{feff}// code\n",
      origin: .online(host: "music.example", link: nil))
    let c = Script(id: "three", name: "A", script: "// different")
    let plan = try library.mergeSources([a, b, c])
    XCTAssertEqual(plan.added, 2)
    XCTAssertEqual(plan.skipped, 1)
    XCTAssertEqual(library.scripts, [a, c])
    try library.changeScripts([a, b, c])
    XCTAssertEqual(Script.duplicateIDs(in: library.scripts), ["one", "two"])
    XCTAssertEqual(library.duplicateLabels(for: b), ["A（1）"])
    library.activeID = b.id
    library.fallbackIDs = [a.id, c.id]
    try library.mergeSources([a])
    XCTAssertEqual(library.scripts, [a, b, c])
    XCTAssertEqual(library.fallbackIDs, [a.id, c.id])
    XCTAssertEqual(library.active, b)
  }

  func testPrivateLinkDefaults() {
    XCTAssertTrue(SourceDownload.rememberByDefault(url.absoluteString))
    XCTAssertFalse(SourceDownload.rememberByDefault(url.absoluteString + "?key=demo"))
    XCTAssertFalse(SourceDownload.rememberByDefault(url.absoluteString + "#demo"))
  }

  @MainActor func testTargetedReloadAndMissingLink() throws {
    let library = Library(root: root)
    func fetch(_ code: String) throws -> SourceDownload {
      let data = try JSONEncoder().encode([
        "userApis": [
          Script(id: "a", name: "A", script: code),
          Script(id: "b", name: "B", script: "lx.on();"),
        ]
      ])
      return SourceDownload(
        host: "music.example", scripts: try SourceDownload.parse(data, from: url))
    }
    let old = try fetch(js).scripts[0]
    try library.mergeSources([old])
    library.activeID = old.id
    XCTAssertTrue(old.isOnline)
    XCTAssertNil(old.savedLink)
    let link = url.absoluteString
    let current = try fetch(js).selected(for: old).entries(remembering: link)
    try library.mergeSources(current, replacing: old)
    let marked = try XCTUnwrap(library.active)
    XCTAssertEqual(Library(root: root).scripts.first?.savedLink, link)
    let new = try fetch(js + " // 2")
    XCTAssertThrowsError(try new.selected(for: Script(id: "missing", name: "A", script: js)))
    XCTAssertThrowsError(try library.mergeSources(new.scripts, replacing: marked))
    let update = try new.selected(for: marked).entries(remembering: nil)
    XCTAssertThrowsError(try library.mergeSources(update, replacing: old))
    try library.mergeSources(update, replacing: marked)
    XCTAssertNil(library.active)
    XCTAssertEqual(library.scripts.count, 1)
    XCTAssertNil(library.scripts[0].savedLink)
    XCTAssertTrue(library.scripts[0].script.contains("// 2"))
  }
}
