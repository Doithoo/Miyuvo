import AVFoundation
import XCTest

@testable import Miyuvo

final class SoundTests: XCTestCase {
  private func track(_ name: String, _ seconds: Double, _ folder: URL, level: Float = 0) throws
    -> Song
  {
    let url = folder.appending(path: name + ".wav")
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(seconds * 44100))!
    buffer.frameLength = buffer.frameCapacity
    for c in 0...1 {
      buffer.floatChannelData![c].initialize(repeating: level, count: Int(buffer.frameLength))
    }
    try file.write(from: buffer)
    return Song(
      id: name, name: name, artist: "", album: "", art: "", duration: seconds, url: url,
      source: "local")
  }
  @MainActor func testPauseSeekAndResumeLocalEngine() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let player = Player(Library(root: folder), system: false)
    defer { player.shutdown() }
    let song = try track("pause", 8, folder)
    player.library.guide.resetTips()
    player.play([song])
    XCTAssertNil(player.library.guide.tip)
    try await Task.sleep(for: .milliseconds(650))
    XCTAssertGreaterThan(player.progress.elapsed, 0)
    XCTAssertEqual(player.library.guide.tip, .playback)
    player.library.guide.displayed(.playback)
    player.library.guide.dismiss(.playback)
    player.toggle()
    let paused = player.progress.elapsed
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertEqual(player.progress.elapsed, paused)
    player.toggle()
    try await Task.sleep(for: .milliseconds(500))
    XCTAssertGreaterThan(player.progress.elapsed, paused + 0.15)
    player.toggle()
    player.seek(5)
    XCTAssertFalse(player.playing)
    player.toggle()
    try await Task.sleep(for: .milliseconds(550))
    XCTAssertGreaterThan(player.progress.elapsed, 5.15)
    XCTAssertLessThan(player.progress.elapsed, 6.1)
    XCTAssertEqual(player.library.data.plays(song), 1)
    XCTAssertNil(player.library.guide.tip)
  }

  @MainActor func testBackgroundSleepKeepsSessionAndDoesNotReplayHistory() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let library = Library(root: folder)
    let player = Player(library, system: false)
    defer { player.setMainWindowClosed(false); player.shutdown() }
    let song = try track("sleep", 25, folder)
    player.play([song, try track("next", 25, folder)])
    try await Task.sleep(for: .milliseconds(700))
    player.seek(7)
    library.go(.recent)
    library.listening = true
    player.setMainWindowClosed(true)
    XCTAssertFalse(player.visualsVisible)
    XCTAssertFalse(player.mainWindowVisible)
    XCTAssertFalse(player.hibernateAudio())
    try await Task.sleep(for: .milliseconds(750))
    player.toggle()
    let paused = player.progress.elapsed
    XCTAssertGreaterThan(paused, 7.2)
    player.lyrics = Line.parse("[00:01]Day\n[00:06]Night")
    XCTAssertTrue(player.hibernateAudio())
    XCTAssertFalse(player.hibernateAudio())
    XCTAssertEqual(player.activeLine, 1)
    XCTAssertEqual(player.progress.elapsed, paused)
    XCTAssertEqual(player.queue.count, 2)
    XCTAssertEqual(player.index, 0)
    XCTAssertEqual(player.current?.id, song.id)
    XCTAssertFalse(player.playing)
    player.setMainWindowClosed(false)
    XCTAssertEqual(library.page, .recent)
    XCTAssertTrue(library.listening)
    XCTAssertFalse(player.playing)
    player.toggle()
    try await Task.sleep(for: .milliseconds(650))
    XCTAssertTrue(player.playing)
    XCTAssertGreaterThan(player.progress.elapsed, paused)
    XCTAssertLessThan(player.progress.elapsed, paused + 1.4)
    XCTAssertEqual(library.data.plays(song), 1)
    XCTAssertEqual(library.data.listens?.count, 1)
    player.toggle()
    player.mainWindowVisible = false
    XCTAssertFalse(player.hibernateAudio())
    player.setMainWindowClosed(true)
    player.setMainWindowClosed(false)
    XCTAssertFalse(player.hibernateAudio())
  }

  func testKeyConflicts() {
    XCTAssertTrue(KeyChord.valid(KeyChord.defaults))
    var keys = KeyChord.defaults
    keys[0] = keys[1]
    keys[0].key = "alternate name"
    XCTAssertFalse(KeyChord.valid(keys))
    keys[0].modifiers = 0
    XCTAssertFalse(KeyChord.valid(keys))
  }
  @MainActor func testSpeedAndDisconnect() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let player = Player(Library(root: folder), system: false)
    defer { player.shutdown() }
    let song = try track("mute", 8, folder)
    player.speed = 1.75
    player.play([song])
    try await Task.sleep(for: .milliseconds(1300))
    XCTAssertGreaterThan(player.progress.elapsed, 1.55)
    let position = player.progress.elapsed
    player.chooseOutput("missing")
    XCTAssertFalse(player.playing)
    XCTAssertNotNil(player.failure)
    XCTAssertEqual(player.progress.elapsed, position, accuracy: 0.1)
    player.chooseOutput("")
    XCTAssertFalse(player.playing)
    player.toggle()
    try await Task.sleep(for: .milliseconds(500))
    XCTAssertGreaterThan(player.progress.elapsed, position)
    XCTAssertEqual(player.library.data.plays(song), 1)
  }
  @MainActor func testOverlapAdvancesIntoNextTrack() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let player = Player(Library(root: folder), system: false)
    defer { player.shutdown() }
    player.shuffle = false
    player.loop = .off
    player.sound.transition = .overlap
    player.sound.seconds = 1
    var a = try track("from", 2.4, folder)
    a.album = "A"
    var b = try track("to", 4, folder)
    b.album = "B"
    player.play([a, b])
    for _ in 0..<45 where player.index == 0 { try await Task.sleep(for: .milliseconds(100)) }
    XCTAssertEqual(player.current?.id, b.id)
    XCTAssertEqual(player.joinedTracks, 1)
    XCTAssertGreaterThan(player.progress.elapsed, 0.45)
    XCTAssertEqual(player.library.data.plays(b), 1)
  }
  func testGainAndFade() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let loud = try track("loud", 1, folder, level: 0.5)
    let quiet = try track("quiet", 1, folder, level: 0.005)
    XCTAssertEqual(Sound.gain(loud.url!), -12, accuracy: 0.1)
    XCTAssertEqual(Sound.gain(quiet.url!), 6)
    var sound = Sound()
    sound.transition = .fade
    XCTAssertEqual(sound.envelope(1, 10), 0.5)
    XCTAssertEqual(sound.envelope(5, 10), 1)
    XCTAssertEqual(sound.envelope(9, 10), 0.5)
    XCTAssertEqual(sound.envelope(10, 10), 0)
  }
  @MainActor func testGaplessPriorityAndSleep() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let player = Player(Library(root: folder), system: false)
    defer { player.shutdown() }
    player.shuffle = false
    player.loop = .off
    player.sound.equalize = true
    player.sound.normalize = true
    let a = try track("a", 1.2, folder)
    let b = try track("b", 3, folder)
    let c = try track("c", 1.5, folder)
    try "[00:00]Hello".write(to: folder.appending(path: "c.lrc"), atomically: true, encoding: .utf8)
    player.play([a, b])
    try await Task.sleep(for: .milliseconds(450))
    player.enqueue(c)
    for _ in 0..<28 where player.index == 0 { try await Task.sleep(for: .milliseconds(100)) }
    XCTAssertEqual(player.current?.id, "c")
    XCTAssertEqual(player.joinedTracks, 1)
    XCTAssertTrue(player.priority.isEmpty)
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertEqual(player.lyrics.first?.text, "Hello")
    XCTAssertEqual(player.library.data.recent.map(\.id), ["c", "a"])
    XCTAssertEqual(player.library.data.playCounts, ["a": 1, "c": 1])
    player.stopAtTrackEnd()
    try await Task.sleep(for: .seconds(1.85))
    XCTAssertFalse(player.playing)
    XCTAssertEqual(player.current?.id, "c")
    XCTAssertEqual(player.joinedTracks, 1)
  }
}
