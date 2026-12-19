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
      }
      state.last = CACurrentMediaTime()
    }
  }

  func levels(at time: Double = CACurrentMediaTime(), smooth: Bool = false) -> SIMD32<Float> {
    let snapshot = history.withLock { $0 }
    let age = max(0, time - snapshot.last)
    let fade = Float(max(0, min(1, (0.4 - age) / 0.22)))
    guard smooth, age < snapshot.interval else { return snapshot.values * fade }
    return snapshot.previous + (snapshot.values - snapshot.previous)
      * Float(age / snapshot.interval)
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

// Only the active glyph and the few points behind the playhead redraw.
struct PulseView: View {
  enum Style {
    case row, compact, expanded
    var count: Int {
      switch self {
      case .row: 5
      case .compact: 9
      case .expanded: 17
      }
    }
  }
  @Environment(Player.self) private var player
  @Environment(\.accessibilityReduceMotion) private var reduce
  let style: Style
  var tint: Color = .primary

  var body: some View {
    let active =
      player.showPulse && !reduce && player.playing && !player.waiting
      && player.current?.live == false
    Group {
      if active {
        let pulse = player.pulse
        TimelineView(.animation(minimumInterval: 1.0 / 24)) { _ in
          let levels = pulse.levels(smooth: true)
          Canvas { context, size in
            let pitch = size.width / CGFloat(style.count)
            let width = min(pitch * 0.58, style == .expanded ? 2.4 : 1.9)
            for i in 0..<style.count {
              let age = style.count - 1 - i
              let level = CGFloat(levels[style == .row ? age * 2 : age])
              let height: CGFloat
              if style == .row {
                let base: CGFloat = i == 1 || i == 3 ? 6 : i == 2 ? 4 : 2
                let peak = i == 0 || i == 4 ? size.height * 0.65 : size.height
                height = base + (peak - base) * level
              } else {
                let taper = sin(.pi * (CGFloat(i) + 0.5) / CGFloat(style.count))
                let baseline: CGFloat = style == .compact ? 3 : 4
                height = baseline + (size.height - baseline) * level * taper
                if height <= baseline + 0.3 { continue }
              }
              let rect = CGRect(
                x: pitch * (CGFloat(i) + 0.5) - width / 2,
                y: (size.height - height) / 2, width: width, height: height)
              context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(tint))
            }
          }
        }
      } else if style == .row {
        Image(systemName: "waveform").foregroundStyle(tint)
      }
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}
