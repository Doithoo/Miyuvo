import XCTest

@testable import Miyuvo

final class DesignConsistencyTests: XCTestCase {
  private var temporary: URL {
    FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  }
  private func song(_ id: Int) -> Song {
    LX.song(
      source: "wy", name: "Song \(id)", artist: "Artist \(id)", duration: 120,
      meta: ["songId": id])
  }

  @MainActor func testMuteFollowsPlayerAcrossViewsAndZeroFromWheel() {
    let root = temporary
    defer { try? FileManager.default.removeItem(at: root) }
    let player = Player(Library(root: root), system: false)
    defer { player.shutdown() }
    for level in [0.1, 0.2, 0.8] {
      for immersive in [false, true] {
        player.library.listening = immersive
        player.volume = level
        player.toggleMute()
        XCTAssertEqual(player.volume, 0)
        player.library.listening.toggle()
        player.toggleMute()
        XCTAssertEqual(player.volume, level)
        player.volume = VolumeScroll.adjust(level, by: -100)
        player.toggleMute()
        XCTAssertEqual(player.volume, level)
      }
    }
  }

  @MainActor func testTransportAndStatusShareConditions() {
    let root = temporary
    defer { try? FileManager.default.removeItem(at: root) }
    let player = Player(Library(root: root), system: false)
    defer { player.shutdown() }
    XCTAssertFalse(player.canSkip)
    player.append([song(1)])
    player.seek(10)
    for shuffle in [true, false] {
      for mode in [LoopMode.off, .all, .one] {
        player.shuffle = shuffle
        player.loop = mode
        player.next()
        player.previous()
        XCTAssertFalse(player.canSkip)
        XCTAssertEqual(player.progress.elapsed, 10)
        XCTAssertFalse(player.waiting)
      }
    }
    player.append([song(1)])
    XCTAssertTrue(player.canSkip)
    player.playing = true
    player.select(0)
    XCTAssertTrue(player.playing)
    player.waiting = true
    XCTAssertEqual(player.playbackStatus, "正在加载")
    XCTAssertEqual(player.playAction, "取消加载")
    player.select(0)
    XCTAssertTrue(player.waiting)
    player.toggle()
    XCTAssertEqual(player.playbackStatus, "已暂停")
    player.failure = "offline"
    XCTAssertEqual(player.playbackStatus, "播放失败")
  }

  @MainActor func testMissingFilesNeverFallBackToStreamingAndSurviveQueueRestore() async throws {
    let root = temporary
    defer { try? FileManager.default.removeItem(at: root) }
    let lib = Library(root: root)
    let player = Player(lib, system: false)
    defer { player.shutdown() }
    let tracks = [song(1), song(2), song(3)]
    let files = tracks.map { root.appending(path: $0.id + ".wav") }
    try Data(repeating: 0, count: 50).write(to: files[1])
    try Data().write(to: files[2])
    try lib.downloads.persist(
      zip(tracks, files).map { OfflineTrack(song: $0, file: $1, bytes: 9000) })
    XCTAssertEqual(lib.downloads.playable(tracks), [tracks[1]])
    XCTAssertEqual(lib.downloads.inventory(tracks).bytes, 50)
    XCTAssertEqual(lib.downloads.diskUsage.audio, 50)
    player.playDownloads(tracks, at: 0)
    XCTAssertTrue(player.queue.isEmpty)
    XCTAssertNotNil(lib.notice)
    player.playDownloads(tracks, at: 1)
    XCTAssertEqual(player.queue, [tracks[1]])
    XCTAssertEqual(player.index, 0)
    // Simulate a removal after the user presses Return but before resolution starts.
    try FileManager.default.removeItem(at: files[1])
    try await Task.sleep(for: .milliseconds(100))
    XCTAssertFalse(player.waiting)
    XCTAssertTrue(player.failure?.contains("下载文件不可用") == true)
    XCTAssertFalse(lib.showSources)
    XCTAssertTrue(lib.downloads.playable(tracks).isEmpty)
    XCTAssertEqual(lib.downloads.diskUsage.audio, 0)
    player.prepareForUpgrade()
    let next = Player(Library(root: root), system: false)
    defer { next.shutdown() }
    XCTAssertEqual(next.downloadsOnly, [tracks[1].id])
    next.toggle()
    try await Task.sleep(for: .milliseconds(100))
    XCTAssertFalse(next.library.showSources)
    XCTAssertNotNil(next.failure)
  }

  @MainActor func testDownloadQueueKeepsItsFileRequirementWhenMoved() throws {
    let root = temporary
    defer { try? FileManager.default.removeItem(at: root) }
    let lib = Library(root: root)
    let player = Player(lib, system: false)
    defer { player.shutdown() }
    player.loop = .off
    player.shuffle = false
    let first = song(1)
    let second = song(2)
    let saved = song(3)
    player.append([first, second])
    let file = root.appending(path: "fixture.wav")
    try Data([1]).write(to: file)
    try lib.downloads.persist([OfflineTrack(song: saved, file: file, bytes: 1)])
    lib.go(.downloads)
    _ = lib.drag([saved, song(4)])
    lib.go(.queue)
    XCTAssertTrue(lib.draggedFromDownloads)
    player.insert(lib.dragged, before: 1, fromDownloads: lib.draggedFromDownloads)
    XCTAssertEqual(player.queue, [first, saved, second])
    player.reorder(1, before: 2, after: true)
    XCTAssertEqual(player.queue.last, saved)
    player.prioritize(2)
    XCTAssertEqual(player.downloadsOnly, [saved.id])
    XCTAssertEqual(player.nextPositions.first, 1)
    XCTAssertEqual(player.queue[1], saved)
    player.remove(at: 1)
    XCTAssertTrue(player.downloadsOnly.isEmpty)
    player.queueSelection([song(4), saved], next: false, fromDownloads: true)
    XCTAssertEqual(player.queue, [first, second, saved])
    XCTAssertEqual(player.downloadsOnly, [saved.id])
    try FileManager.default.removeItem(at: file)
    player.queueSelection([saved], next: true, fromDownloads: true)
    XCTAssertEqual(player.queue.count, 3)
    XCTAssertNotNil(lib.notice)
  }

  func testShufflePreviousWorksBeforeFirstDrawAndCanReturn() {
    var order = PlaybackOrder()
    let prior = order.previous(from: 0, count: 3, shuffle: true)
    XCTAssertEqual(prior, 2)
    XCTAssertEqual(order.next(from: prior, count: 3, shuffle: true, wrap: false), 0)
    XCTAssertEqual(order.previous(from: 0, count: 3, shuffle: true), prior)
  }

  @MainActor func testDownloadPlanMatchesConfirmationAcrossPages() throws {
    let root = temporary
    defer { try? FileManager.default.removeItem(at: root) }
    let lib = Library(root: root)
    let job = Downloads.Job(paused: true, song: song(1), group: nil)
    try JSONEncoder().encode([job]).write(to: root.appending(path: "PendingDownloads.json"))
    let store = Downloads(root: root)
    let url = root.appending(path: "download.wav")
    try Data([1]).write(to: url)
    try store.persist([OfflineTrack(song: song(2), file: url, bytes: 1)])
    var local = song(3)
    local.source = "local"
    let unavailable = [local, Catalog.stations[0], song(1), song(2)]
    XCTAssertTrue(store.candidates(unavailable).fresh.isEmpty)
    let all = unavailable + (4...65).map(song) + [song(4)]
    let plan = store.candidates(all)
    XCTAssertEqual(plan.fresh.count, 62)
    store.ask(all)
    XCTAssertEqual(plan.fresh, store.pending)
    XCTAssertEqual(plan.duplicates, store.duplicates)
    XCTAssertEqual(store.skipped, 5)
    XCTAssertTrue(lib.downloads.jobs.isEmpty)
  }

  func testAlbumGroupingAndDiscOrder() throws {
    var a = song(1)
    var b = song(2)
    var c = song(3)
    a.album = "夜航"
    b.album = a.album
    c.album = a.album
    a.discNumber = 2
    b.discNumber = 1
    c.discNumber = 1
    b.trackNumber = 2
    c.trackNumber = 1
    XCTAssertEqual(WorkKey.groups([a, b], albums: true).count, 2)
    a.albumArtist = "Various"
    b.albumArtist = "Various"
    c.albumArtist = "Various"
    XCTAssertEqual(WorkKey.groups([a, b, c], albums: true)[WorkKey(a)], [c, b, a])
    XCTAssertEqual(WorkKey.groups([a, b, c], albums: false).count, 3)
  }

  func testSelectionSurvivesSortingAndDoesNotMigrateBetweenQueueSlots() {
    let tracks = (1...102).map(song)
    let row = TrackSelection(id: tracks[1].id, position: 1)
    let reversed = Array(tracks.reversed())
    let updated = row.resolved(in: reversed, queue: false)
    XCTAssertEqual(updated?.position, 100)
    XCTAssertEqual(updated.map { TrackPages.page(containing: $0.position) }, 2)
    XCTAssertEqual(updated?.resolved(in: tracks, queue: false), row)
    XCTAssertNil(row.resolved(in: reversed, queue: true))
    XCTAssertNil(row.resolved(in: [tracks[1]], queue: true))
    XCTAssertEqual(row.resolved(in: [tracks[1], tracks[1]], queue: true), row)
  }

  func testSettingNamesAliasesAndPriority() {
    for item in Setting.allCases {
      XCTAssertTrue(Setting.results(item.title).contains(item), item.title)
      XCTAssertTrue(Setting.results(item.tab.item.0 + " › " + item.title).contains(item))
    }
    XCTAssertEqual(Setting.results("音量").prefix(2), [.volume, .normalize])
    for (query, target) in [
      (" 播放速度 ", Setting.speed), ("倍速", .speed), ("离线播放", .offline),
      ("自定义音源", .sourceImport), ("代理方式", .proxy), ("均衡器", .eq),
      ("flac", .quality), ("快进", .windowKeys), ("搜索记录", .history),
    ] {
      XCTAssertTrue(Setting.results(query).contains(target), query)
    }
    XCTAssertTrue(Setting.results("查无此设置").isEmpty)
  }

  func testPresetMatchesActualBandsEvenAfterEdits() {
    var sound = Sound()
    for preset in Sound.Preset.allCases {
      sound.bands = preset.bands
      XCTAssertEqual(sound.preset, preset)
      sound.bands[2] += 1
      XCTAssertNil(sound.preset)
      sound.bands[2] -= 1
      sound.equalize.toggle()
      XCTAssertEqual(sound.preset, preset)
    }
    XCTAssertEqual(
      QualityLabel.choices.map(QualityLabel.display), ["128 kbps", "320 kbps", "FLAC", "FLAC 24 位"])
    XCTAssertEqual(QualityLabel.display("other"), "other")
  }

  @MainActor func testAnchoringAndPaging() {
    for width: CGFloat in [890, 1000, 1160, 1520] {
      let field = CGRect(x: 270, y: 100, width: 410, height: 34)
      XCTAssertEqual(AnchoredSearchPanel.leftEdge(field: field, windowWidth: width), field.minX)
    }
    XCTAssertFalse(PageIndicator(index: 0, total: 1, hasNext: false).visible)
    XCTAssertFalse(PageIndicator(index: 0, total: nil, hasNext: false).visible)
    XCTAssertEqual(PageIndicator(index: 1, total: nil, hasNext: false).label, "第 2 页")
    let last = PageIndicator(index: 9, total: 10, hasNext: false)
    XCTAssertEqual(last.reserve, PageIndicator(index: 8, total: 10, hasNext: true).reserve)
    XCTAssertEqual(last.label, "10 / 10")
    XCTAssertEqual(last.spoken, "第 10 页，共 10 页")
  }
}
