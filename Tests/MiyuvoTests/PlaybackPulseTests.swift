import AVFoundation
import XCTest

@testable import Miyuvo

final class PlaybackPulseTests: XCTestCase {
  func testRecordHoldsItsAngleWhilePausedAndWrapsSmoothly() {
    var clock = VinylRotation()
    XCTAssertEqual(clock.degrees(at: 10), 0)
    clock.setSpinning(true, at: 10)
    XCTAssertEqual(clock.degrees(at: 17.5), 90)
    clock.setSpinning(false, at: 25)
    XCTAssertEqual(clock.degrees(at: 900), 180)
    clock.setSpinning(true, at: 900)
    XCTAssertEqual(clock.degrees(at: 900), 180)
    XCTAssertEqual(clock.degrees(at: 914), 348)
    XCTAssertEqual(clock.degrees(at: 915), 0)
    XCTAssertEqual(clock.degrees(at: 916), 12)
  }

  func testFullWidthSpectrumUsesBothChannelsWithoutDroppingBands() {
    var sample = PulseFrame()
    for i in 0..<32 { XCTAssertEqual(sample.column(i), 0) }
    for band in 0..<16 {
      sample.left[band] = Float(band + 1) / 32
      sample.right[band] = Float(band + 17) / 32
    }
    for band in 0..<16 {
      XCTAssertEqual(sample.column(15 - band), CGFloat(band + 1) / 32)
      XCTAssertEqual(sample.column(16 + band), CGFloat(band + 17) / 32)
    }
  }

  @MainActor func testRecordMotionAcrossStylesAndVisibility() {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let player = Player(Library(root: dir), system: false)
    defer { player.shutdown() }
    let radio = Catalog.stations[0]
    var local = radio
    local.source = "local"
    player.queue = [local]
    player.playing = true
    for style in PulseStyle.allCases {
      player.pulseStyle = style
      XCTAssertTrue(player.motionActive(reduce: false))
      XCTAssertFalse(player.motionActive(reduce: true))
      player.waiting = true
      XCTAssertFalse(player.motionActive(reduce: false))
      player.waiting = false
      player.visualsVisible = false
      XCTAssertFalse(player.motionActive(reduce: false))
      player.visualsVisible = true
      player.playing = false
      XCTAssertFalse(player.motionActive(reduce: false))
      player.playing = true
      player.showPulse = false
      XCTAssertFalse(player.motionActive(reduce: false))
      player.showPulse = true
    }
    player.queue = [radio]
    XCTAssertFalse(player.motionActive(reduce: false))
  }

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
    pulse.setDemand(.off)
    XCTAssertEqual(pulse.frame().travel, 0)
    XCTAssertEqual(sample(0.5), 0)
    pulse.setDemand(.spectrum)
    XCTAssertGreaterThan(sample(0.5), 0)
  }

  func testColumnsSeparateFrequenciesAndStereoChannels() throws {
    for interleaved in [false, true] {
      let pulse = PlaybackPulse()
      let format = try XCTUnwrap(
        AVAudioFormat(
          commonFormat: .pcmFormatFloat32,
          sampleRate: 48000, channels: 2, interleaved: interleaved))
      let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024))
      buffer.frameLength = 1024
      let channels = try XCTUnwrap(buffer.floatChannelData)
      for block in 0..<8 {
        for i in 0..<1024 {
          let phase = Float(block * 1024 + i) * 2 * .pi / 48000
          channels[0][i * buffer.stride] = 0.1 * sin(phase * 110)
          channels[1][i * buffer.stride] = 0.1 * sin(phase * 3800)
        }
        pulse.measure(buffer.audioBufferList, frames: 1024, rate: 48000)
      }
      let sample = pulse.frame(smooth: false)
      XCTAssertGreaterThan(sample.left[2], 0.5)
      XCTAssertGreaterThan(sample.right[12], 0.5)
      XCTAssertLessThan(sample.right[2], 0.1)
      XCTAssertLessThan(sample.left[12], 0.1)
      XCTAssertEqual(pulse.frame(at: CACurrentMediaTime() + 1).left, .zero)
      pulse.setDemand(.off)
      pulse.measure(buffer.audioBufferList, frames: 1024, rate: 48000)
      XCTAssertEqual(pulse.frame(smooth: false).right, .zero)
    }
  }

  func testMonoColumnsMirrorAndSettleAfterSilence() throws {
    let pulse = PlaybackPulse()
    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
    let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024))
    buffer.frameLength = 1024
    let samples = try XCTUnwrap(buffer.floatChannelData)[0]
    for i in 0..<1024 { samples[i] = 0.1 * sin(Float(i) * 2 * .pi * 440 / 44100) }
    pulse.measure(buffer.audioBufferList, frames: 1024, rate: 44100)
    let sample = pulse.frame(smooth: false)
    XCTAssertEqual(sample.left, sample.right)
    XCTAssertGreaterThan(sample.left.max(), 0.4)
    samples.update(repeating: 0, count: 1024)
    for _ in 0..<32 { pulse.measure(buffer.audioBufferList, frames: 1024, rate: 44100) }
    XCTAssertLessThan(pulse.frame(smooth: false).left.max(), 0.005)
    pulse.reset()
    XCTAssertEqual(pulse.frame().left, .zero)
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
    player.requestPulse(.spectrum, id: UUID())
    player.volume = 0.65
    let song = Song(
      id: "test", name: "test", artist: "", album: "", art: "", duration: 5, url: url,
      source: "local")
    player.play([song])
    for _ in 0..<40 where player.pulse.levels().max() < 0.1 {
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertGreaterThan(player.pulse.levels().max(), 0.1)
    XCTAssertGreaterThan(player.pulse.frame(smooth: false).left.max(), 0.05)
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

  @MainActor func testStyleChangesKeepAudioAndSelectionAcrossPulseToggle() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let player = Player(Library(root: dir), system: false)
    defer { player.shutdown() }
    let url = dir.appending(path: "styles.wav")
    try tone(url)
    let song = Song(
      id: "styles", name: "styles", artist: "", album: "", art: "", duration: 5, url: url,
      source: "local")
    player.play([song])
    for _ in 0..<40 where player.preciseTime <= 0.1 {
      try await Task.sleep(for: .milliseconds(50))
    }
    let meter = player.pulse
    XCTAssertEqual(player.pulseStyle, .columns)
    for style in [PulseStyle.strings, .spatial, .minimal, .columns] {
      let before = player.preciseTime
      player.pulseStyle = style
      try await Task.sleep(for: .milliseconds(150))
      XCTAssertTrue(player.playing)
      XCTAssertTrue(player.pulse === meter)
      XCTAssertGreaterThan(player.preciseTime, before)
      XCTAssertEqual(player.current?.id, song.id)
      XCTAssertTrue(player.showPulse)
    }
    player.pulseStyle = .strings
    player.showPulse = false
    player.showPulse = true
    XCTAssertEqual(player.pulseStyle, .strings)
    XCTAssertTrue(player.playing)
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
    var bandPeak: Float = 0
    for _ in 0..<25 {
      try await Task.sleep(for: .milliseconds(50))
      maximum = max(maximum, pulse.levels().max())
      bandPeak = max(bandPeak, pulse.frame(smooth: false).left.max())
    }
    XCTAssertGreaterThan(player.currentTime().seconds, 0.3)
    XCTAssertGreaterThan(maximum, 0.1)
    XCTAssertGreaterThan(bandPeak, 0.1)
  }

  @MainActor func testDemandFollowsConsumersAcrossPlaybackAndVisibility() {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let player = Player(Library(root: root), system: false)
    defer {
      player.shutdown()
      try? FileManager.default.removeItem(at: root)
    }
    var track = Catalog.stations[0]
    track.source = "local"
    player.queue = [track]
    player.playing = true
    let row = UUID(), overlay = UUID(), otherRow = UUID()
    XCTAssertEqual(player.pulse.demand, .off)
    player.requestPulse(.meter, id: row)
    XCTAssertEqual(player.pulse.demand, .meter)
    player.requestPulse(.spectrum, id: overlay)
    player.requestPulse(.off, id: row)
    XCTAssertEqual(player.pulse.demand, .spectrum)
    player.requestPulse(.meter, id: otherRow)
    player.requestPulse(.off, id: overlay)
    XCTAssertEqual(player.pulse.demand, .meter)
    player.visualsVisible = false
    XCTAssertEqual(player.pulse.demand, .off)
    player.visualsVisible = true
    XCTAssertEqual(player.pulse.demand, .meter)
    player.waiting = true
    XCTAssertEqual(player.pulse.demand, .off)
    player.waiting = false
    player.showPulse = false
    XCTAssertEqual(player.pulse.demand, .off)
    player.showPulse = true
    player.playing = false
    XCTAssertEqual(player.pulse.demand, .off)
    player.playing = true
    XCTAssertEqual(player.pulse.demand, .meter)
    player.requestPulse(.off, id: otherRow)
    XCTAssertEqual(player.pulse.demand, .off)
  }

  func testRowAnalysisUsesFourBandsAndClearsHistoryAcrossTransitions() throws {
    for interleaved in [false, true] {
      let format = try XCTUnwrap(AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 2, interleaved: interleaved))
      let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024))
      buffer.frameLength = 1024
      let channels = try XCTUnwrap(buffer.floatChannelData)
      for i in 0..<1024 {
        let phase = Float(i) * 2 * .pi / 48000
        channels[0][i * buffer.stride] = 0.1 * sin(phase * 100)
        channels[1][i * buffer.stride] = 0.1 * sin(phase * 5600)
      }
      let pulse = PlaybackPulse(demand: .meter)
      func sample() -> PulseFrame {
        pulse.measure(buffer.audioBufferList, frames: 1024, rate: 48000)
        return pulse.frame(smooth: false)
      }
      let frame = sample()
      XCTAssertGreaterThan(frame.bars[0], 0.1)
      XCTAssertGreaterThan(frame.bars[3], 0.1)
      XCTAssertEqual(frame.left, .zero)
      XCTAssertEqual(frame.right, .zero)
      XCTAssertEqual(frame.levels, .zero)
      pulse.reset()
      XCTAssertEqual(pulse.frame().bars, .zero)
      XCTAssertGreaterThan(sample().bars.max(), 0)
      pulse.setDemand(.spectrum)
      XCTAssertEqual(pulse.frame().bars, .zero)
      XCTAssertGreaterThan(sample().left.max(), 0)
      pulse.setDemand(.off)
      XCTAssertEqual(sample().bars, .zero)
      XCTAssertEqual(pulse.frame().right, .zero)
    }
  }
}
