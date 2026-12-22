import AVFoundation
import Accelerate
import MediaToolbox
import SwiftUI
import os

// Four broad bands for the small row meter, sixteen per channel for immersive
// visuals. Only filter state and envelopes survive an audio callback.
private struct FrequencyBands<Bands: SIMD & Sendable> where Bands.Scalar == Float {
  private var rate = 0.0
  private var gain = Bands.zero
  private var a1 = Bands.zero
  private var a2 = Bands.zero
  private var z1 = Bands.zero
  private var z2 = Bands.zero
  private var envelope = Bands.zero

  mutating func measure(_ input: UnsafePointer<Float>, stride: Int, count: Int, rate: Double)
    -> Bands
  {
    if rate != self.rate {
      self = Self()
      self.rate = rate
      let compact = Bands.scalarCount == 4
      let top = min(compact ? 5600 : 11000, rate * 0.42)
      let bottom = compact ? 100.0 : 55.0
      for i in 0..<Bands.scalarCount {
        let frequency = bottom * pow(top / bottom, Double(i) / Double(Bands.scalarCount - 1))
        let angle = 2 * Double.pi * frequency / rate
        let alpha = sin(angle) / (compact ? 1.5 : 9)
        gain[i] = Float(alpha / (1 + alpha))
        a1[i] = Float(-2 * cos(angle) / (1 + alpha))
        a2[i] = Float((1 - alpha) / (1 + alpha))
      }
    }
    var power = Bands.zero
    for i in 0..<count {
      let x = input[i * stride]
      let drive = gain * (x.isFinite ? x : 0)
      let y = drive + z1
      z1 = z2 - a1 * y
      z2 = -drive - a2 * y
      power += y * y
    }
    let seconds = Float(Double(count) / rate)
    let attack = 1 - exp(-seconds / 0.013)
    let release = 1 - exp(-seconds / 0.092)
    for i in 0..<Bands.scalarCount {
      let rms = sqrt(power[i] / Float(count))
      let level = min(1, max(0, sqrt(rms) * (2.55 + Float(i) * (Bands.scalarCount == 4 ? 0.45 : 0.115)) - 0.045))
      envelope[i] += (level - envelope[i]) * (level > envelope[i] ? attack : release)
    }
    return envelope
  }
}

struct PulseFrame {
  var bars = SIMD4<Float>.zero
  var levels = SIMD32<Float>.zero
  var travel = 0.0
  var left = SIMD16<Float>.zero
  var right = SIMD16<Float>.zero
}

// Each playback source owns its history, so late callbacks cannot affect the next song.
final class PlaybackPulse: Sendable {
  enum Demand: Int, Sendable { case off, meter, spectrum }

  private struct History: Sendable {
    var current = PulseFrame()
    var previous = PulseFrame()
    var left = FrequencyBands<SIMD16<Float>>()
    var right = FrequencyBands<SIMD16<Float>>()
    var smallLeft = FrequencyBands<SIMD4<Float>>()
    var smallRight = FrequencyBands<SIMD4<Float>>()
    var last = 0.0
    var interval = 0.0
    var demand: Demand = .spectrum
  }
  private let history: OSAllocatedUnfairLock<History>
  init(demand: Demand = .spectrum) {
    history = OSAllocatedUnfairLock(initialState: History(demand: demand))
  }

  var demand: Demand { history.withLock { $0.demand } }

  func setDemand(_ demand: Demand) {
    history.withLock {
      if $0.demand != demand { $0 = History(demand: demand) }
    }
  }

  func reset() {
    history.withLock { $0 = History(demand: $0.demand) }
  }

  // Called from the audio callback. Never wait for the UI or retain PCM buffers.
  func measure(_ buffers: UnsafePointer<AudioBufferList>, frames: Int, rate: Double) {
    guard frames > 0, (8000...384000).contains(rate) else { return }
    let audio = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: buffers))
    _ = history.withLockIfAvailable { state in
      guard state.demand != .off else { return }
      let windows = max(1, Int((Double(frames) / rate / 0.023).rounded()))
      let step = (frames + windows - 1) / windows
      state.previous = state.current
      state.interval = min(0.1, Double(frames) / rate)
      for start in stride(from: 0, to: frames, by: step) {
        let length = min(step, frames - start)
        var rms: Float = 0
        var bars = SIMD4<Float>.zero
        var measured = 0
        for buffer in audio {
          let channels = Int(buffer.mNumberChannels)
          guard channels > 0, let data = buffer.mData,
            (start + length) * channels <= Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
          else { continue }
          let samples = data.assumingMemoryBound(to: Float.self) + start * channels
          if state.demand == .spectrum {
            var level: Float = 0
            vDSP_rmsqv(samples, 1, &level, vDSP_Length(length * channels))
            if level.isFinite { rms = max(rms, level) }
          }
          for channel in 0..<min(2 - measured, channels) {
            if state.demand == .meter {
              if measured == 0 {
                bars = state.smallLeft.measure(
                  samples + channel, stride: channels, count: length, rate: rate)
              } else {
                let right = state.smallRight.measure(
                  samples + channel, stride: channels, count: length, rate: rate)
                for i in 0..<4 { bars[i] = max(bars[i], right[i]) }
              }
            } else if measured == 0 {
              state.current.left = state.left.measure(
                samples + channel, stride: channels, count: length, rate: rate)
            } else {
              state.current.right = state.right.measure(
                samples + channel, stride: channels, count: length, rate: rate)
            }
            measured += 1
          }
        }
        if state.demand == .meter {
          state.current.bars = bars
          continue
        }
        if measured == 0 { state.current.left = .zero }
        if measured < 2 { state.current.right = state.current.left }
        // During a transition both the list and spectrum can be on screen.
        for i in 0..<16 {
          bars[i / 4] = max(bars[i / 4], state.current.left[i], state.current.right[i])
        }
        state.current.bars = bars
        // Compress peaks, keep silence flat, soften the falling edge.
        let value = min(1, max(0, sqrt(rms) * 1.85 - 0.025))
        let previous = state.current.levels[0]
        let amount = min(1, Float(Double(length) / rate) * (value > previous ? 65 : 20))
        for i in (1..<32).reversed() { state.current.levels[i] = state.current.levels[i - 1] }
        state.current.levels[0] = previous + (value - previous) * amount
        // Advance the folds by audio energy, never wall time. Silence holds the shape.
        state.current.travel += Double(state.current.levels[0]) * Double(length) / rate
      }
      state.last = CACurrentMediaTime()
    }
  }

  func levels(at time: Double = CACurrentMediaTime(), smooth: Bool = false) -> SIMD32<Float> {
    frame(at: time, smooth: smooth).levels
  }

  func frame(at time: Double = CACurrentMediaTime(), smooth: Bool = true)
    -> PulseFrame
  {
    let (previous, current, last, interval) = history.withLock {
      ($0.previous, $0.current, $0.last, $0.interval)
    }
    let age = max(0, time - last)
    if smooth, age < interval {
      let t = Float(age / interval)
      return PulseFrame(
        bars: previous.bars + (current.bars - previous.bars) * t,
        levels: previous.levels + (current.levels - previous.levels) * t,
        travel: previous.travel + (current.travel - previous.travel) * Double(t),
        left: previous.left + (current.left - previous.left) * t,
        right: previous.right + (current.right - previous.right) * t)
    }
    let fade = Float(max(0, min(1, (0.4 - age) / 0.22)))
    return PulseFrame(
      bars: current.bars * fade, levels: current.levels * fade, travel: current.travel,
      left: current.left * fade, right: current.right * fade)
  }

  func observe(_ node: AVAudioNode) {
    let format = node.outputFormat(forBus: 0)
    guard format.commonFormat == .pcmFormatFloat32 else { return }
    let rate = format.sampleRate
    #if compiler(>=6.4)
      if #available(macOS 27, *) {
        try? node.installAudioTap(onBus: 0, bufferSize: 1024, format: nil) { [self] buffer, _ in
          buffer.withUnsafeAudioBufferList { measure($0, frames: buffer.frameLength, rate: rate) }
        }
        return
      }
    #endif
    installLegacyTap(node, rate: rate)
  }

  @available(macOS, deprecated: 27)
  private func installLegacyTap(_ node: AVAudioNode, rate: Double) {
    node.installTap(onBus: 0, bufferSize: 1024, format: nil) { [self] buffer, _ in
      measure(buffer.audioBufferList, frames: Int(buffer.frameLength), rate: rate)
    }
  }

  // Installed on a ready, finite audio track only. Leave live streams and
  // unsupported formats untouched. Always pass the source audio through.
  @MainActor func observe(_ item: AVPlayerItem) {
    guard item.audioMix == nil, item.duration.seconds.isFinite,
      let track = item.tracks.compactMap(\.assetTrack).first(where: { $0.mediaType == .audio })
    else { return }
    let context = TapContext(self)
    var callbacks = MTAudioProcessingTapCallbacks(
      version: 0, clientInfo: Unmanaged.passUnretained(context).toOpaque(),
      init: { _, info, storage in
        guard let info else { return }
        storage.pointee = Unmanaged<TapContext>.fromOpaque(info).retain().toOpaque()
      },
      finalize: { tap in TapContext.storage(tap).release() },
      prepare: { tap, _, format in
        let stream = format.pointee
        let floats =
          stream.mFormatID == kAudioFormatLinearPCM && stream.mBitsPerChannel == 32
          && stream.mFormatFlags & kAudioFormatFlagIsFloat != 0
        TapContext.storage(tap).takeUnretainedValue().rate = floats ? stream.mSampleRate : 0
      },
      unprepare: nil,
      process: { tap, frames, _, buffers, count, flags in
        guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flags, nil, count) == noErr
        else {
          count.pointee = 0
          return
        }
        let context = TapContext.storage(tap).takeUnretainedValue()
        context.pulse.measure(UnsafePointer(buffers), frames: count.pointee, rate: context.rate)
      })
    var tap: MTAudioProcessingTap?
    let status = withExtendedLifetime(context) {
      MTAudioProcessingTapCreate(
        nil, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap)
    }
    guard status == noErr, let tap else { return }
    let input = AVMutableAudioMixInputParameters(track: track)
    input.audioTapProcessor = tap
    let mix = AVMutableAudioMix()
    mix.inputParameters = [input]
    item.audioMix = mix
  }

  private final class TapContext {
    let pulse: PlaybackPulse
    var rate = 0.0
    init(_ pulse: PlaybackPulse) { self.pulse = pulse }
    static func storage(_ tap: MTAudioProcessingTap) -> Unmanaged<TapContext> {
      .fromOpaque(MTAudioProcessingTapGetStorage(tap))
    }
  }
}
