import AVFoundation
import Accelerate
import SwiftUI

struct Sound: Codable, Equatable {
  enum Transition: String, CaseIterable, Codable {
    case normal = "标准"
    case continuous = "无缝"
    case fade = "淡入淡出"
    case overlap = "交叉渐变"
  }
  enum Preset: String, CaseIterable {
    case flat = "平直"
    case voice = "人声"
    case bass = "低音"
    case bright = "明亮"
    var bands: [Float] {
      switch self {
      case .flat: [0, 0, 0, 0, 0]
      case .voice: [-2, 0, 3, 2, 0]
      case .bass: [5, 2, 0, -1, 0]
      case .bright: [-1, 0, 1, 3, 4]
      }
    }
  }
  var preset: Preset? { Preset.allCases.first { $0.bands == bands } }
  var equalize = false
  var bands = [Float](repeating: 0, count: 5)
  var normalize = false
  var transition = Transition.continuous
  var seconds = 2.0
  static let frequencies: [Float] = [80, 300, 1000, 3500, 10000]
  static func load() -> Self {
    guard let bytes = UserDefaults.standard.data(forKey: "sound"),
      let value = try? JSONDecoder().decode(Self.self, from: bytes), value.bands.count == 5,
      value.bands.allSatisfy({ (-9...9).contains($0) }), (1...8).contains(value.seconds)
    else { return Sound() }
    return value
  }
  func envelope(_ time: Double, _ length: Double) -> Float {
    guard transition == .fade, length > 0 else { return 1 }
    return Float(max(0, min(1, min(time, length - time) / min(seconds, length / 2))))
  }
  // Estimate RMS and peak from distributed windows, keeping analysis cost bounded.
  static func gain(_ url: URL) -> Float {
    guard let file = try? AVAudioFile(forReading: url), file.length > 0,
      let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 16384),
      let channels = buffer.floatChannelData
    else { return 0 }
    let windows = min(24, Int((file.length + 16383) / 16384))
    var sum: Float = 0
    var peak: Float = 0
    var count: Float = 0
    for i in 0..<windows {
      if Task.isCancelled { return 0 }
      file.framePosition = max(0, file.length - 16384) * Int64(i) / Int64(max(1, windows - 1))
      guard (try? file.read(into: buffer)) != nil, buffer.frameLength > 0 else { continue }
      for ch in 0..<Int(file.processingFormat.channelCount) {
        var energy: Float = 0
        var maximum: Float = 0
        let n = vDSP_Length(buffer.frameLength)
        vDSP_svesq(channels[ch], 1, &energy, n)
        vDSP_maxmgv(channels[ch], 1, &maximum, n)
        peak = max(peak, maximum)
        sum += energy
        count += Float(n)
      }
    }
    guard count > 0, peak > 0.001, sum.isFinite, sum > 0 else { return 0 }
    return max(-16, min(6, -18 - 10 * log10(sum / count), -1 - 20 * log10(peak)))
  }
}

@MainActor final class LocalAudio {
  private let engine = AVAudioEngine()
  private let pitch = AVAudioUnitTimePitch()
  func setSpeed(_ speed: Double) {
    pitch.rate = Float(speed)
    pitch.bypass = speed == 1
  }
  private var node = AVAudioPlayerNode()
  private var incoming = AVAudioPlayerNode()
  private let mixer = AVAudioMixerNode()
  private var overlap: Double = 0
  private let eq = AVAudioUnitEQ(numberOfBands: 5)
  private var file: AVAudioFile
  var url: URL { file.url }
  var background = false
  var formatInfo: String {
    let format = file.fileFormat
    return
      "\(file.url.pathExtension.uppercased()) · \(Int(format.sampleRate)) Hz · \(format.channelCount) 声道"
  }
  private var queued: AVAudioFile?
  private var origin: Int64 = 0
  private var generation = 0
  private var clockTask: Task<Void, Never>?
  private var scan: Task<Float, Never>?
  private var gain: Float = 0
  private var options: Sound
  var volume: Float
  var onInterrupted: (() -> Void)?
  var onTick: ((Double) -> Void)?
  var onEnd: ((Bool) -> Void)?
  var duration: Double { Double(file.length) / file.processingFormat.sampleRate }
  var hasNext: Bool { queued != nil }
  var elapsed: Double {
    guard let at = node.lastRenderTime, let time = node.playerTime(forNodeTime: at) else {
      return max(0, -Double(origin) / file.processingFormat.sampleRate)
    }
    return max(
      0, min(duration, Double(time.sampleTime - origin) / file.processingFormat.sampleRate))
  }
  static func read(_ url: URL) -> AVAudioFile? {
    guard url.isFileURL, let f = try? AVAudioFile(forReading: url), f.length > 0,
      f.length <= Int64(UInt32.max),
      (1...2).contains(f.processingFormat.channelCount),
      (8000...192000).contains(f.processingFormat.sampleRate)
    else { return nil }
    return f
  }
  init(
    _ file: AVAudioFile, sound: Sound, volume: Float, device: AudioDeviceID? = nil,
    speed: Double = 1, pulse: PlaybackPulse, muted: Bool = false
  ) throws {
    self.file = file
    self.volume = volume
    options = sound
    if var device {
      guard let unit = engine.outputNode.audioUnit,
        AudioUnitSetProperty(
          unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device,
          UInt32(MemoryLayout<AudioDeviceID>.size)) == noErr
      else { throw Problem("无法连接所选音频设备。") }
    }
    engine.attach(pitch)
    setSpeed(speed)
    engine.attach(node)
    engine.attach(eq)
    engine.attach(incoming)
    engine.attach(mixer)
    engine.connect(node, to: mixer, fromBus: 0, toBus: 0, format: file.processingFormat)
    engine.connect(incoming, to: mixer, fromBus: 0, toBus: 1, format: file.processingFormat)
    engine.connect(mixer, to: eq, format: file.processingFormat)
    engine.connect(eq, to: pitch, format: file.processingFormat)
    engine.connect(pitch, to: engine.mainMixerNode, format: file.processingFormat)
    guard engine.outputNode.outputFormat(forBus: 0).channelCount > 0 else {
      throw Problem("没有音频输出")
    }
    configure(sound)
    if muted { engine.mainMixerNode.outputVolume = 0 }
    pulse.observe(pitch)
    try engine.start()
    analyze()
  }
  func configure(_ sound: Sound) {
    let changed = options.normalize != sound.normalize
    options = sound
    for (i, band) in eq.bands.enumerated() {
      band.filterType = .parametric
      band.bandwidth = 1.5
      band.frequency = min(Sound.frequencies[i], Float(file.processingFormat.sampleRate) * 0.45)
      band.gain = sound.bands[i]
      band.bypass = !sound.equalize
    }
    if changed { analyze() }
    applyGain()
  }
  private func applyGain() {
    let headroom = options.equalize ? max(0, options.bands.max() ?? 0) : 0
    eq.globalGain = (options.normalize ? gain : 0) - headroom
  }
  private func analyze() {
    scan?.cancel()
    gain = 0
    applyGain()
    guard options.normalize else { return }
    let url = file.url
    let job = Task.detached(priority: .utility) { Sound.gain(url) }
    scan = job
    Task { [weak self] in
      let db = await job.value
      guard let self, !job.isCancelled else { return }
      self.gain = db
      self.applyGain()
    }
  }
  func start(at seconds: Double, playing: Bool) {
    generation += 1
    node.stop()
    incoming.stop()
    overlap = 0
    queued = nil
    let first = min(
      file.length - 1, Int64(max(0, min(duration, seconds)) * file.processingFormat.sampleRate))
    origin = -first
    schedule(file, from: first)
    node.volume = volume * options.envelope(seconds, duration)
    if playing { resume() } else { pause() }
  }
  func append(_ next: AVAudioFile, crossfade: Bool = false) -> Bool {
    guard queued == nil, next.processingFormat == file.processingFormat else { return false }
    queued = next
    let span = min(
      duration / 2, Double(next.length) / next.processingFormat.sampleRate / 2, options.seconds,
      duration - elapsed)
    if crossfade && span > 0.2 {
      overlap = span
      incoming.volume = 0
      schedule(next, from: 0, on: incoming)
      incoming.play()
    } else {
      schedule(next, from: 0)
    }
    return true
  }
  private func schedule(
    _ segment: AVAudioFile, from first: Int64, on target: AVAudioPlayerNode? = nil
  ) {
    let token = generation
    (target ?? node).scheduleSegment(
      segment, startingFrame: first, frameCount: UInt32(segment.length - first), at: nil,
      completionCallbackType: .dataPlayedBack
    ) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.generation == token else { return }
        if let next = self.queued {
          if self.overlap > 0 {
            let finished = self.node
            self.node = self.incoming
            self.incoming = finished
            finished.stop()
            self.origin = 0
            self.overlap = 0
            self.node.volume = self.volume
          } else {
            self.origin += self.file.length
          }
          self.file = next
          self.queued = nil
          self.analyze()
          self.onEnd?(true)
        } else {
          self.onEnd?(false)
        }
      }
    }
  }
  func resume() {
    if !engine.isRunning { try? engine.start() }
    guard engine.isRunning else {
      onInterrupted?()
      return
    }
    node.play()
    if overlap > 0 { incoming.play() }
    clockTask?.cancel()
    clockTask = Task { [weak self] in
      while !Task.isCancelled {
        guard let self else { return }
        guard self.engine.isRunning else {
          self.onInterrupted?()
          return
        }
        let time = self.elapsed
        let remaining = self.duration - time
        let interval: Int
        if self.overlap > 0 {
          let fraction = Float(min(1, max(0, (self.duration - time) / self.overlap)))
          self.node.volume = self.volume * fraction
          self.incoming.volume = self.volume * (1 - fraction)
          interval = 20
        } else {
          let gain = self.volume * self.options.envelope(time, self.duration)
          if self.node.volume != gain { self.node.volume = gain }
          let fading = self.options.transition == .fade
            && min(time, remaining) <= self.options.seconds + 0.4
          // Keep the fine clock for fades, gapless transitions and prefetch.
          let relaxed = self.background && remaining > 12 && time > 1 && !fading
          interval = fading ? 40 : relaxed ? 400 : 140
        }
        self.onTick?(time)
        try? await Task.sleep(for: .milliseconds(interval))
      }
    }
  }
  func pause() {
    clockTask?.cancel()
    node.pause()
    if overlap > 0 { incoming.pause() }
    engine.pause()
  }
  func stop() {
    generation += 1
    clockTask?.cancel()
    scan?.cancel()
    node.stop()
    incoming.stop()
    engine.stop()
    queued = nil
  }
}

struct SoundPane: View {
  @Environment(Player.self) private var player
  var body: some View {
    @Bindable var player = player
    return Form {
      Section("播放输出") {
        Picker(
          "音频设备",
          selection: Binding(get: { player.outputs.selection }, set: { player.chooseOutput($0) })
        ) {
          Text("跟随系统").tag("")
          if !player.outputs.selection.isEmpty && player.outputs.selected == nil {
            Text("设备未连接").tag(player.outputs.selection)
          }
          ForEach(player.outputs.devices) { device in Text(device.name).tag(device.id) }
        }.setting(.output)
        Picker("播放速度", selection: $player.speed) {
          ForEach(Player.speeds, id: \.self) { speed in
            Text(String(format: "%g×", speed)).tag(speed)
          }
        }.pickerStyle(.segmented).setting(.speed)
        Text("仅影响 Miyuvo。切换设备会从当前位置重新载入，指定设备断开时暂停。变速保持音调，直播始终以原速播放。").font(.callout)
          .foregroundStyle(.secondary)
      }
      Section {
        Picker("曲目衔接", selection: $player.sound.transition) {
          ForEach(Sound.Transition.allCases, id: \.self) { Text($0.rawValue) }
        }.pickerStyle(.segmented).setting(.transition)
        if player.sound.transition == .fade || player.sound.transition == .overlap {
          Slider(value: $player.sound.seconds, in: 1...8, step: 1) {
            Text("过渡时长 \(Int(player.sound.seconds)) 秒")
          }
        }
        Toggle("音量均衡", isOn: $player.sound.normalize).setting(.normalize)
      } footer: {
        Text("本地衔接需要采样率和声道一致。在线交叉渐变需开启提前缓冲。按曲序连续播放同专辑时保留原始衔接。")
      }
      Section {
        Toggle("五段均衡器", isOn: $player.sound.equalize).setting(.eq)
          .onChange(of: player.sound.equalize) { _, value in
            if value { UsageCounts.shared.use(.eq) }
          }
        HStack {
          ForEach(Sound.Preset.allCases, id: \.self) { preset in
            let selected = player.sound.preset == preset
            Button {
              player.sound.bands = preset.bands
              player.sound.equalize = true
            } label: {
              Text(preset.rawValue).padding(.horizontal, 14)
                .overlay(alignment: .leading) {
                  if selected {
                    Image(systemName: "checkmark").font(.caption.bold()).accessibilityHidden(true)
                  }
                }
            }.accessibilityAddTraits(selected ? .isSelected : [])
          }
          if player.sound.preset == nil { Text("自定义").foregroundStyle(.secondary).font(.callout) }
        }
        ForEach(0..<5, id: \.self) { i in
          HStack {
            Text(["80 Hz", "300 Hz", "1 kHz", "3.5 kHz", "10 kHz"][i]).frame(
              width: 65, alignment: .leading)
            Slider(value: $player.sound.bands[i], in: -9...9, step: 1).accessibilityLabel(
              "\(Int(Sound.frequencies[i])) 赫兹")
            Text(String(format: "%+.0f dB", player.sound.bands[i])).monospacedDigit().frame(
              width: 52, alignment: .trailing)
          }.disabled(!player.sound.equalize)
        }
      }
    }
  }
}
