import AVFoundation
import Accelerate
import MediaToolbox
import SwiftUI
import os

// Store only short-term loudness. Each playback source owns its own history, so
// callbacks from a replaced item can never draw over the next song.
final class PlaybackPulse: Sendable {
  private struct History: Sendable {
    var values = SIMD32<Float>(repeating: 0)
    var previous = SIMD32<Float>(repeating: 0)
    var last = 0.0
    var interval = 0.0
    var travel = 0.0
    var previousTravel = 0.0
    var enabled = true
  }
  private let history: OSAllocatedUnfairLock<History>
  init(enabled: Bool = true) {
    history = OSAllocatedUnfairLock(initialState: History(enabled: enabled))
  }

  func reset(enabled: Bool = true) {
    history.withLock { $0 = History(enabled: enabled) }
  }

  // Called from the audio callback. Never wait for the UI or retain PCM buffers.
  func measure(_ buffers: UnsafePointer<AudioBufferList>, frames: Int, rate: Double) {
    guard frames > 0, (8000...384000).contains(rate) else { return }
    let audio = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: buffers))
    let windows = max(1, Int((Double(frames) / rate / 0.023).rounded()))
    let step = (frames + windows - 1) / windows
    _ = history.withLockIfAvailable { state in
      guard state.enabled else { return }
      state.previous = state.values
      state.previousTravel = state.travel
      state.interval = min(0.1, Double(frames) / rate)
      for start in stride(from: 0, to: frames, by: step) {
        let length = min(step, frames - start)
        var rms: Float = 0
        for buffer in audio {
          let channels = Int(buffer.mNumberChannels)
          guard channels > 0, let data = buffer.mData,
            (start + length) * channels <= Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
          else { continue }
          let samples = data.assumingMemoryBound(to: Float.self) + start * channels
          var level: Float = 0
          vDSP_rmsqv(samples, 1, &level, vDSP_Length(length * channels))
          if level.isFinite { rms = max(rms, level) }
        }
        // Compress peaks, keep silence flat, soften the falling edge.
        let value = min(1, max(0, sqrt(rms) * 1.85 - 0.025))
        let previous = state.values[0]
        let amount = min(1, Float(Double(length) / rate) * (value > previous ? 65 : 20))
        for i in (1..<32).reversed() { state.values[i] = state.values[i - 1] }
        state.values[0] = previous + (value - previous) * amount
        // Advance the folds by audio energy, never wall time. Silence holds the shape.
        state.travel += Double(state.values[0]) * Double(length) / rate
      }
      state.last = CACurrentMediaTime()
    }
  }

  func levels(at time: Double = CACurrentMediaTime(), smooth: Bool = false) -> SIMD32<Float> {
    frame(at: time, smooth: smooth).levels
  }

  func frame(at time: Double = CACurrentMediaTime(), smooth: Bool = true)
    -> (levels: SIMD32<Float>, travel: Double)
  {
    let snapshot = history.withLock { $0 }
    let age = max(0, time - snapshot.last)
    let fade = Float(max(0, min(1, (0.4 - age) / 0.22)))
    guard smooth, age < snapshot.interval else { return (snapshot.values * fade, snapshot.travel) }
    let t = age / snapshot.interval
    return (
      snapshot.previous + (snapshot.values - snapshot.previous) * Float(t),
      snapshot.previousTravel + (snapshot.travel - snapshot.previousTravel) * t
    )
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
