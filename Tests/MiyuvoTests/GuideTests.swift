import XCTest

@testable import Miyuvo

@MainActor final class GuideTests: XCTestCase {
  func testSourceLinkUsesTheInstalledReleaseTag() {
    XCTAssertEqual(
      LicenseInfo.sourceURL(version: "4.7.3").absoluteString,
      "https://github.com/Doithoo/Miyuvo/tree/v4.7.3")
    for version in [nil, "", "4.7", "4.7.3/other", "4.7.3-beta"] {
      XCTAssertEqual(LicenseInfo.sourceURL(version: version), ProjectLink.repository.url)
    }
  }

  func testOfficialLinksAndSettingsSearch() {
    XCTAssertEqual(ProjectLink.allCases.map(\.url.absoluteString), [
      "https://doithoo.github.io/Miyuvo/",
      "https://doithoo.github.io/Miyuvo/guide.html",
      "https://github.com/Doithoo/Miyuvo",
    ])
    for term in ["官网", "使用指南", "在线使用指南", "GitHub 仓库", "源码"] {
      XCTAssertTrue(Setting.results(term).contains(.projectLinks), term)
    }
    XCTAssertEqual(Setting.projectLinks.tab, .general)
  }

  private func fixture(_ body: (Library, UserDefaults) async throws -> Void) async throws {
    let name = "guide-test-" + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    let root = FileManager.default.temporaryDirectory.appending(path: name)
    let library = Library(root: root, searchDefaults: defaults)
    defer {
      library.flush()
      try? FileManager.default.removeItem(at: root)
      defaults.removePersistentDomain(forName: name)
    }
    try await body(library, defaults)
  }
  private let song = LX.song(
    source: "kw", name: "Guide", artist: "Test", duration: 90, meta: ["songId": "123"])
  private var script: Script {
    Script(
      id: "guide", name: "Test",
      script: """
        lx.on('request', ({info}) => info.musicInfo.songmid === '123' ? 'https://example.invalid/test' : '');
        lx.send('inited', {sources:{kw:{qualitys:['128k']}, kg:{actions:['musicUrl']}, tx:{actions:['lyric']}}});
        """)
  }
  func testNewUserMaySkipAndReopenWithoutResettingTips() async throws {
    try await fixture { library, prefs in
      library.prepareGuide()
      let guide = library.guide
      XCTAssertTrue(guide.presented)
      XCTAssertEqual(guide.page, .welcome)
      XCTAssertTrue(guide.hasTips)
      guide.offer(.tracks)
      XCTAssertNil(guide.tip)
      guide.close()
      XCTAssertNil(guide.takeAction())
      guide.offer(.tracks)
      guide.displayed(.tracks)
      guide.dismiss(.tracks)
      let next = Guide(defaults: prefs)
      next.firstLaunch(empty: true)
      XCTAssertFalse(next.presented)
      next.open(.welcome)
      next.close()
      next.offer(.tracks)
      XCTAssertNil(next.tip)
      next.offer(.search)
      XCTAssertEqual(next.tip, .search)
    }
  }
  func testUpgradeDoesNotEnrollExistingUsers() async throws {
    try await fixture { library, prefs in
      prefs.set(true, forKey: "welcomed")
      library.prepareGuide()
      XCTAssertFalse(library.guide.presented)
      XCTAssertFalse(library.guide.hasTips)
      library.guide.open(.quick)
      XCTAssertTrue(library.guide.presented)
      XCTAssertFalse(library.guide.hasTips)
    }
  }
  func testMigrationAndReadFailuresDoNotTriggerWelcome() async throws {
    for i in 0..<5 {
      try await fixture { library, _ in
        switch i {
        case 0: library.data.lists = [Playlist(name: "Empty")]
        case 1: library.scripts = [script]
        case 2: library.data.recent = [song]
        case 3: library.notice = "Load failed"
        default: library.data.last = song
        }
        library.prepareGuide()
        XCTAssertFalse(library.guide.presented)
        XCTAssertFalse(library.guide.hasTips)
      }
    }
  }
  func testOnlyOneTipAndStaleDismissalCannotHideNewTip() async throws {
    try await fixture { library, prefs in
      let guide = library.guide
      guide.resetTips()
      for tip in GuideTip.allCases {
        guide.offer(tip)
        XCTAssertEqual(guide.tip, tip)
        guide.displayed(tip)
      }
      guide.dismiss(.tracks)
      XCTAssertEqual(guide.tip, .download)
      guide.dismiss(.download)
      XCTAssertFalse(guide.hasTips)
      let next = Guide(defaults: prefs)
      for tip in GuideTip.allCases { next.offer(tip) }
      XCTAssertNil(next.tip)
      next.resetTips()
      next.offer(.tracks)
      next.disableTips()
      XCTAssertNil(next.tip)
      XCTAssertFalse(Guide(defaults: prefs).hasTips)
    }
  }
  func testPublicMusicPreservesBothPlatforms() async throws {
    try await fixture { library, _ in
      library.browseSource = .tx
      library.provider = .library
      library.explorePublicMusic()
      XCTAssertEqual(library.browseSource, .tx)
      XCTAssertEqual(library.provider, .library)
      guard case .shelf(let shelf) = library.page else { return XCTFail() }
      XCTAssertEqual(shelf.source, .audius)
      XCTAssertEqual(shelf.key, "time:week")
    }
  }
  func testMissingSourceDoesNotAutoplayAfterSetup() async throws {
    try await fixture { library, _ in
      let player = Player(library, system: false)
      defer { player.shutdown() }
      player.play([song])
      for _ in 0..<50 where !library.guide.presented {
        try await Task.sleep(for: .milliseconds(20))
      }
      let guide = library.guide
      XCTAssertEqual(guide.page, .required)
      XCTAssertEqual(guide.requested, song)
      XCTAssertFalse(player.playing)
      guide.show(.setup)
      XCTAssertTrue(library.showSources)
      guide.close()
      XCTAssertNil(guide.takeAction())
      XCTAssertNil(guide.requested)
      XCTAssertEqual(player.queue, [song])
      guide.open(.required, requested: song)
      guide.show(.setup)
      guide.close(.retry(song))
      XCTAssertEqual(guide.takeAction(), .retry(song))
      XCTAssertNil(guide.takeAction())
    }
  }
  func testInitializationWithoutSongNeverInvokesRequestHandler() async throws {
    try await fixture { library, _ in
      var item = script
      item.script = """
        lx.on('request', () => { throw new TypeError('no song should be requested'); });
        lx.send('inited', {sources:{kg:{actions:['musicUrl']}, tx:{actions:['lyric']}}});
        """
      try library.mergeSources([item])
      XCTAssertNil(library.active)
      XCTAssertNil(library.verificationSong(nil))
      library.activeID = item.id
      let result = try await library.verifySource(item, song: nil, route: .init())
      XCTAssertTrue(result.contains("酷狗"))
      XCTAssertFalse(result.contains("QQ音乐"))
      XCTAssertTrue(result.contains("尚未验证"))
      XCTAssertNil(library.successes[item.id])
      XCTAssertTrue(library.data.recent.isEmpty)
    }
  }
  func testNoMusicPlatformFailsInitialization() async throws {
    try await fixture { library, _ in
      var item = script
      item.script = "lx.on('request',()=>{}); lx.send('inited',{sources:{kw:{actions:['lyric']}}});"
      try library.mergeSources([item])
      library.activeID = item.id
      do {
        _ = try await library.verifySource(item, song: nil, route: .init())
        XCTFail()
      } catch {
        XCTAssertTrue(error.localizedDescription.contains("兼容"))
      }
      XCTAssertEqual(library.sourceStatus[item.id], "测试初始化失败")
      XCTAssertNil(library.successes[item.id])
    }
  }
  func testAddressCheckDoesNotStartPlaybackOrSelectImportedSource() async throws {
    try await fixture { library, _ in
      try library.mergeSources([script])
      do {
        _ = try await library.verifySource(script, song: song, route: .init())
        XCTFail()
      } catch { XCTAssertNil(library.active) }
      XCTAssertTrue(library.attempts.isEmpty)
      library.activeID = script.id
      library.data.lists = [Playlist(name: "Guide", songs: [song])]
      XCTAssertEqual(library.verificationSong(nil), song)
      let result = try await library.verifySource(script, song: song, route: .init())
      XCTAssertTrue(result.contains("未播放音频"))
      XCTAssertEqual(library.sourceStatus[script.id], "测试取址成功")
      XCTAssertTrue(library.successes.isEmpty)
      XCTAssertTrue(library.data.recent.isEmpty)
      XCTAssertNil(library.data.last)
    }
  }

  func testHelpBackNavigationAndDownloadCannotResumePlayback() async throws {
    try await fixture { library, _ in
      let guide = library.guide
      guide.open(.quick)
      guide.show(.migration)
      guide.show(.setup)
      guide.back()
      XCTAssertEqual(guide.page, .migration)
      guide.back()
      XCTAssertEqual(guide.page, .quick)
      XCTAssertFalse(guide.canReturn)
      guide.close()
      guide.open(.setup, requested: song)
      XCTAssertFalse(guide.resumeRequested)
      XCTAssertEqual(guide.requested, song)
      guide.close()
      XCTAssertNil(guide.takeAction())
    }
  }
  func testCancellationDoesNotMarkSourceFailedOrOverwriteHealth() async throws {
    try await fixture { library, _ in
      var source = script
      source.script = """
        lx.on('request', () => new Promise(resolve => setTimeout(() => resolve('https://example.invalid/test'), 500)));
        lx.send('inited', {sources:{kw:{actions:['musicUrl']}}});
        """
      try library.mergeSources([source])
      library.activeID = source.id
      library.sourceStatus[source.id] = "previous"
      let request = Task { try await library.verifySource(source, song: self.song, route: .init()) }
      try await Task.sleep(for: .milliseconds(60))
      request.cancel()
      do {
        _ = try await request.value
        XCTFail("Cancelled verification succeeded")
      } catch is CancellationError {}
      XCTAssertEqual(library.sourceStatus[source.id], "previous")
      XCTAssertTrue(library.attempts.isEmpty)
    }
  }
}
