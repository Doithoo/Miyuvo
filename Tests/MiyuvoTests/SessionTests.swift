import AVFoundation
import XCTest

@testable import Miyuvo

final class SessionTests: XCTestCase {
  private var root: URL {
    FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  }
  private func song(_ id: String) -> Song {
    Song(
      id: id, name: id, artist: "Demo", album: "Demo", art: "mist", duration: 180,
      url: nil, source: "local")
  }

  func testShuffleVisitsEveryPositionOnceAndCanRetrace() throws {
    for count in [1, 2, 9, 136] {
      var order = PlaybackOrder()
      var route = [count - 1]
      for _ in 1..<count {
        route.append(
          try XCTUnwrap(order.next(from: route.last!, count: count, shuffle: true, wrap: false)))
      }
      XCTAssertEqual(Set(route), Set(0..<count))
      XCTAssertNil(order.next(from: route.last!, count: count, shuffle: true, wrap: false))
      let previous = order.previous(from: route.last!, count: count, shuffle: true)
      if count > 1 {
        XCTAssertEqual(previous, route[count - 2])
        XCTAssertEqual(
          order.next(from: previous, count: count, shuffle: true, wrap: false), route.last)
        XCTAssertNotEqual(
          order.next(from: route.last!, count: count, shuffle: true, wrap: true), route.last)
      }
    }
  }

  func testPrioritySurvivesEditingAndShuffle() {
    for shuffle in [false, true] {
      var order = PlaybackOrder()
      XCTAssertEqual(order.insertNext(after: 1), 2)
      XCTAssertEqual(order.insertNext(after: 1), 3)
      order.remove(0)
      XCTAssertEqual(order.priority, [1, 2])
      XCTAssertEqual(order.next(from: 0, count: 4, shuffle: shuffle, wrap: false), 1)
      XCTAssertEqual(order.next(from: 1, count: 4, shuffle: shuffle, wrap: false), 2)
      XCTAssertEqual(order.next(from: 2, count: 4, shuffle: shuffle, wrap: false), 3)
      XCTAssertNil(order.next(from: 3, count: 4, shuffle: shuffle, wrap: false))
    }
  }

  @MainActor func testRestoreDuplicateQueueEntryAndPriorities() {
    let dir = root
    defer { try? FileManager.default.removeItem(at: dir) }
    let first = Player(Library(root: dir), system: false)
    first.append([song("A"), song("B"), song("A"), song("C")])
    first.index = 2
    first.seek(80)
    first.prioritize(1)
    first.enqueue(song("D"))
    XCTAssertEqual(first.queue.map(\.name), ["A", "A", "B", "D", "C"])
    XCTAssertEqual(first.index, 1)
    XCTAssertEqual(first.progress.elapsed, 80)
    first.shutdown()
    let second = Player(Library(root: dir), system: false)
    XCTAssertEqual(second.queue, first.queue)
    XCTAssertEqual(second.index, 1)
    XCTAssertEqual(second.priority, [2, 3])
    XCTAssertFalse(second.playing)
    XCTAssertFalse(second.waiting)
    XCTAssertTrue(second.library.data.recent.isEmpty)
    XCTAssertEqual(second.progress.elapsed, 80)
    second.remove(at: 2)
    XCTAssertEqual(second.priority, [2])
    second.remove(at: 1)
    XCTAssertEqual(second.current?.name, "D")
    XCTAssertEqual(second.progress.elapsed, 0)
    XCTAssertTrue(second.priority.isEmpty)
    second.clearQueue()
    second.shutdown()
    let third = Player(Library(root: dir), system: false)
    defer { third.shutdown() }
    XCTAssertTrue(third.queue.isEmpty)
    XCTAssertFalse(third.canSuggestQueue)
  }

  @MainActor func testOptOutAndLegacyFallback() {
    let dir = root
    defer { try? FileManager.default.removeItem(at: dir) }
    let lib = Library(root: dir)
    lib.record(song("A"))
    let first = Player(lib, system: false)
    first.append([song("B")])
    first.seek(28)
    first.shutdown()
    let restored = Player(Library(root: dir), system: false)
    XCTAssertEqual(restored.queue.count, 2)
    restored.rememberQueue = false
    restored.shutdown()
    XCTAssertNil(lib.restoreSession())
    let legacy = Player(Library(root: dir), system: false)
    defer { legacy.shutdown() }
    XCTAssertEqual(legacy.queue, [song("A")])
    XCTAssertEqual(legacy.progress.elapsed, 0)
  }

  @MainActor func testInvalidSessionDoesNotAffectLibrary() throws {
    let dir = root
    defer { try? FileManager.default.removeItem(at: dir) }
    let lib = Library(root: dir)
    lib.like(song("Keep"))
    lib.saveSession(
      PlaybackSession(
        songs: [song("A")], index: 1, elapsed: 99, order: PlaybackOrder(), shuffle: false))
    XCTAssertNil(lib.restoreSession())
    try Data("invalid".utf8).write(to: dir.appending(path: "Queue.json"))
    XCTAssertNil(lib.restoreSession())
    lib.flush()
    XCTAssertEqual(Library(root: dir).data.likes, [song("Keep")])
    XCTAssertEqual(PlaybackSession.position(10, for: Catalog.stations[0]), 0)
    XCTAssertEqual(PlaybackSession.position(-1, for: song("A")), 0)
    XCTAssertEqual(PlaybackSession.position(180, for: song("A")), 0)
  }

  @MainActor func testSaveQueueAsIndependentPlaylist() {
    let dir = root
    defer { try? FileManager.default.removeItem(at: dir) }
    let lib = Library(root: dir)
    let player = Player(lib, system: false)
    player.append([song("A"), song("B"), song("A")])
    lib.beginPlaylist(player.queue)
    lib.create("存下来的歌")
    XCTAssertEqual(lib.data.lists.first?.songs, [song("A"), song("B")])
    XCTAssertEqual(player.queue.count, 3)
    XCTAssertTrue(lib.creatingWith.isEmpty)
    player.shutdown()
  }

  @MainActor func testStopAfterTrackOverridesRepeatAndIsExclusive() {
    let dir = root
    defer { try? FileManager.default.removeItem(at: dir) }
    let p = Player(Library(root: dir), system: false)
    defer { p.shutdown() }
    p.append([song("A"), song("B")])
    p.loop = .one
    p.stopAtTrackEnd()
    p.setSleep(minutes: 15)
    XCTAssertFalse(p.stopAfterTrack)
    p.stopAtTrackEnd()
    XCTAssertNil(p.sleepEnd)
    p.next(automatic: true)
    XCTAssertFalse(p.playing)
    XCTAssertFalse(p.stopAfterTrack)
    XCTAssertEqual(p.index, 0)
    p.clearQueue()
    p.append([Catalog.stations[0]])
    p.stopAtTrackEnd()
    XCTAssertFalse(p.stopAfterTrack)
  }

  @MainActor func testResumeActuallySeeksBeforePlayback() async throws {
    let dir = root
    defer { try? FileManager.default.removeItem(at: dir) }
    let lib = Library(root: dir)
    let file = dir.appending(path: "resume.wav")
    do {
      let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
      let wav = try AVAudioFile(forWriting: file, settings: format.settings)
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 16)!
      buffer.frameLength = buffer.frameCapacity
      buffer.floatChannelData![0].initialize(repeating: 0, count: Int(buffer.frameLength))
      try wav.write(from: buffer)
    }
    let songs = await LocalFiles.scan([file])
    XCTAssertEqual(songs.count, 1)
    let first = Player(lib, system: false)
    first.append(songs)
    first.seek(9)
    first.shutdown()
    let resumed = Player(Library(root: dir), system: false)
    defer { resumed.shutdown() }
    XCTAssertEqual(resumed.progress.elapsed, 9)
    resumed.toggle()
    try await Task.sleep(for: .seconds(1.6))
    XCTAssertGreaterThan(resumed.progress.elapsed, 9.2)
    XCTAssertEqual(resumed.library.data.recent.count, 1)
    resumed.toggle()
    resumed.seek(-20)
    XCTAssertEqual(resumed.progress.elapsed, 0)
    XCTAssertEqual(resumed.library.data.plays(songs[0]), 1)
    resumed.prepareForUpgrade()
    let continued = Player(Library(root: dir), system: false)
    defer { continued.shutdown() }
    continued.toggle()
    try await Task.sleep(for: .milliseconds(620))
    XCTAssertGreaterThan(continued.progress.elapsed, 0)
    XCTAssertEqual(continued.library.data.plays(songs[0]), 1)
    continued.play(songs)
    try await Task.sleep(for: .milliseconds(620))
    XCTAssertEqual(continued.library.data.plays(songs[0]), 2)
  }
}
