import CryptoKit
import XCTest

@testable import Miyuvo

final class UpdateTests: XCTestCase {
  @MainActor
  func testMigrationKeepsAutomaticUpdatesAndRemovesPrivateOption() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    for enabled in [true, false] {
      defaults.set(enabled, forKey: "automaticUpdates")
      defaults.set(true, forKey: "privateReleases")
      let updates = Updates(defaults: defaults)
      XCTAssertNil(defaults.object(forKey: "privateReleases"))
      XCTAssertEqual(updates.automatic, enabled)
      XCTAssertEqual(defaults.bool(forKey: "automaticUpdates"), enabled)
    }
    XCTAssertTrue(Setting.results("私有版本").isEmpty)
    XCTAssertTrue(Setting.results("GitHub CLI").isEmpty)
    XCTAssertTrue(Setting.results("GitHub").contains(.check))
  }

  func testPublicManifestAndVersionPinnedArchive() {
    let info = ReleaseInfo(
      architecture: ReleaseInfo.arch, version: "4.7.1", build: 107, hash: "", signature: "")
    let root = "https://github.com/Doithoo/Miyuvo/releases/"
    XCTAssertEqual(
      Distribution.manifestURL.absoluteString, root + "latest/download/Update-\(ReleaseInfo.arch).json")
    XCTAssertEqual(
      Distribution.archiveURL(for: info).absoluteString,
      root + "download/v4.7.1/Miyuvo-4.7.1-\(ReleaseInfo.arch).zip")
  }

  func testSignatureAndArchiveIntegrity() throws {
    let key = Curve25519.Signing.PrivateKey()
    let bytes = Data("fixture".utf8)
    let digest = Data(SHA256.hash(data: bytes)).base64EncodedString()
    let arch = ReleaseInfo.arch
    let sig = try key.signature(for: Data("\(arch)\n1.0.1\n22\n\(digest)".utf8))
      .base64EncodedString()
    let release = ReleaseInfo(
      architecture: arch, version: "1.0.1", build: 22, hash: digest, signature: sig)
    try release.verify(key.publicKey.rawRepresentation)
    try release.checkArchive(bytes)
    XCTAssertThrowsError(try release.checkArchive(Data()))
    let wrong = ReleaseInfo(
      architecture: arch, version: "1.0.1", build: 23, hash: digest, signature: sig)
    XCTAssertThrowsError(try wrong.verify(key.publicKey.rawRepresentation))
    XCTAssertThrowsError(
      try release.verify(Curve25519.Signing.PrivateKey().publicKey.rawRepresentation))
  }

  func testReleaseUpgradeInTemporaryFolder() async throws {
    guard let folder = ProcessInfo.processInfo.environment["MIYUVO_RELEASE_TEST"] else {
      throw XCTSkip("Requires signed release files")
    }
    let fm = FileManager.default
    let temp = fm.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: temp) }
    let key = try XCTUnwrap(
      Data(base64Encoded: Data(contentsOf: URL(fileURLWithPath: "Resources/release.pub"))))
    let bundle = temp.appending(path: "Miyuvo.app")
    try fm.createDirectory(at: bundle, withIntermediateDirectories: true)
    let release: PendingRelease
    if folder == "github" {
      let fetched = try await Distribution.check(build: 20, key: key)
      release = try XCTUnwrap(fetched)
      let current = try await Distribution.check(
        build: release.info.build, key: key)
      XCTAssertNil(current)
    } else {
      let directory = URL(fileURLWithPath: folder)
      let info = try JSONDecoder().decode(
        ReleaseInfo.self,
        from: Data(contentsOf: directory.appending(path: "Update-\(ReleaseInfo.arch).json")))
      release = PendingRelease(
        info: info, bytes: try Data(contentsOf: directory.appending(path: info.filename)))
    }
    try Distribution.swap(release, at: bundle, key: key, build: 20, launch: false)
    XCTAssertTrue(fm.isExecutableFile(atPath: bundle.appending(path: "Contents/MacOS/Miyuvo").path))
    XCTAssertThrowsError(
      try Distribution.swap(release, at: bundle, key: key, build: release.info.build, launch: false)
    )
  }
}
