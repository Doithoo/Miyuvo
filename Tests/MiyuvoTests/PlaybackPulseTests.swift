import AVFoundation
import XCTest

@testable import Miyuvo

final class PlaybackPulseTests: XCTestCase {
  func testLevelsFollowAudioAndDropToSilence() throws {
    let pulse = PlaybackPulse()
    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
    let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1056))
    buffer.frameLength = 1056
    let channels = try XCTUnwrap(buffer.floatChannelData)
    func sample(_ value: Float) -> Float {
      channels[0].update(repeating: 0, count: 1056)
      channels[1].update(repeating: value, count: 1056)
      pulse.measure(buffer.audioBufferList, frames: 1056, rate: 48000)
      return pulse.levels()[0]
    }
    XCTAssertEqual(sample(0), 0)
    XCTAssertEqual(pulse.frame(smooth: false).travel, 0)
    let quiet = sample(0.002)
    let start = pulse.frame(smooth: false).travel
    XCTAssertGreaterThan(start, 0)
    let loud = sample(0.1)
    XCTAssertGreaterThan(quiet, 0)
    XCTAssertGreaterThan(loud, quiet)
    let position = pulse.frame(smooth: false).travel
    XCTAssertGreaterThan(position - start, start)
    XCTAssertEqual(pulse.frame(at: CACurrentMediaTime() + 1).travel, position)
    XCTAssertEqual(pulse.levels()[1], quiet)
    XCTAssertEqual(sample(1), 1)
    for _ in 0..<40 { _ = sample(0) }
    XCTAssertLessThan(pulse.levels().max(), 0.02)
    _ = sample(0.5)
    XCTAssertEqual(pulse.levels(at: CACurrentMediaTime() + 1).max(), 0)
    pulse.reset(enabled: false)
    XCTAssertEqual(pulse.frame().travel, 0)
    XCTAssertEqual(sample(0.5), 0)
    pulse.reset()
    XCTAssertGreaterThan(sample(0.5), 0)
  }

  private func tone(_ url: URL) throws {
    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100))
    buffer.frameLength = 44100
    let channels = try XCTUnwrap(buffer.floatChannelData)
    for i in 0..<44100 {
      let level: Float = i % 22050 < 11025 ? 0.15 : 0.003
      let amplitude = level * sin(Float(i) * 2 * .pi * 440 / 44100)
      channels[0][i] = amplitude
      channels[1][i] = amplitude
    }
    for _ in 0..<5 { try file.write(from: buffer) }
  }

  @MainActor func testLocalEngineMetersBeforeMutedOutputAndResets() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let player = Player(Library(root: dir), system: false)
    defer { player.shutdown() }
    let url = dir.appending(path: "pulse.wav")
    try tone(url)
    player.volume = 0.65
    let song = Song(
      id: "test", name: "test", artist: "", album: "", art: "", duration: 5, url: url,
      source: "local")
    player.play([song])
    for _ in 0..<40 where player.pulse.levels().max() < 0.1 {
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertGreaterThan(player.pulse.levels().max(), 0.1)
    player.toggle()
    XCTAssertFalse(player.playing)
    player.showPulse = false
    XCTAssertEqual(player.pulse.levels().max(), 0)
    player.seek(2)
    player.toggle()
    try await Task.sleep(for: .milliseconds(350))
    XCTAssertGreaterThan(player.progress.elapsed, 2)
    XCTAssertEqual(player.pulse.levels().max(), 0)
    player.showPulse = true
    try await Task.sleep(for: .milliseconds(600))
    XCTAssertGreaterThan(player.pulse.levels().max(), 0.1)
  }

  @MainActor func testPlayerItemMeterPreservesPlayback() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
    defer { try? FileManager.default.removeItem(at: url) }
    try tone(url)
    let item = AVPlayerItem(url: url)
    let player = AVPlayer(playerItem: item)
    player.isMuted = true
    defer { player.pause() }
    for _ in 0..<40 where item.status == .unknown {
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertEqual(item.status, .readyToPlay)
    let pulse = PlaybackPulse()
    pulse.observe(item)
    XCTAssertNotNil(item.audioMix)
    player.play()
    var maximum: Float = 0
    for _ in 0..<25 {
      try await Task.sleep(for: .milliseconds(50))
      maximum = max(maximum, pulse.levels().max())
    }
    XCTAssertGreaterThan(player.currentTime().seconds, 0.3)
    XCTAssertGreaterThan(maximum, 0.1)
  }
}
