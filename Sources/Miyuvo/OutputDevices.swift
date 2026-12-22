import CoreAudio
import SwiftUI

struct OutputDevice: Identifiable, Equatable {
  let id: String
  let number: AudioDeviceID
  let name: String
  static let system = AudioObjectID(kAudioObjectSystemObject)
  static func property(_ key: AudioObjectPropertySelector, output: Bool = false)
    -> AudioObjectPropertyAddress
  {
    AudioObjectPropertyAddress(
      mSelector: key,
      mScope: output ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
  }
  static func scalar(_ id: AudioObjectID, _ key: AudioObjectPropertySelector, output: Bool = false)
    -> UInt32
  {
    var address = property(key, output: output)
    var size = UInt32(MemoryLayout<UInt32>.size)
    var value: UInt32 = 0
    guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return 0 }
    return value
  }
  static func string(_ id: AudioObjectID, _ key: AudioObjectPropertySelector) -> String? {
    var address = property(key)
    var size = UInt32(MemoryLayout<CFString?>.size)
    var value: Unmanaged<CFString>?
    guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else {
      return nil
    }
    return value?.takeRetainedValue() as String?
  }
  static func outputs() -> [Self] {
    var address = property(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else {
      return []
    }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / 4)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else {
      return []
    }
    return ids.compactMap { id in
      var streams = property(kAudioDevicePropertyStreams, output: true)
      var count: UInt32 = 0
      guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &count) == noErr, count > 0,
        let uid = string(id, kAudioDevicePropertyDeviceUID),
        let name = string(id, kAudioObjectPropertyName)
      else { return nil }
      return Self(id: uid, number: id, name: name)
    }
  }
}

@MainActor @Observable final class OutputMonitor {
  private(set) var devices = [OutputDevice]()
  private(set) var current: AudioDeviceID = 0
  var selection = ""
  var pauseOnChange = true
  @ObservationIgnored private var listener: AudioObjectPropertyListenerBlock?
  @ObservationIgnored private var watched = [(AudioObjectID, AudioObjectPropertyAddress)]()
  @ObservationIgnored weak var player: Player?
  func start(_ player: Player) {
    self.player = player
    pauseOnChange = UserDefaults.standard.object(forKey: "pauseOnChange") as? Bool ?? true
    selection = UserDefaults.standard.string(forKey: "outputDevice") ?? ""
    refresh()
    let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      Task { @MainActor in self?.refresh() }
    }
    listener = block
    for key in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
      var address = OutputDevice.property(key)
      if AudioObjectAddPropertyListenerBlock(OutputDevice.system, &address, .main, block) == noErr {
        watched.append((OutputDevice.system, address))
      }
    }
  }
  var selected: OutputDevice? { devices.first { $0.id == selection } }
  func refresh() {
    let before = current
    devices = OutputDevice.outputs()
    current =
      selection.isEmpty
      ? OutputDevice.scalar(OutputDevice.system, kAudioHardwarePropertyDefaultOutputDevice)
      : selected?.number ?? 0
    if before != 0 && before != current && (pauseOnChange || !selection.isEmpty) {
      player?.interruptOutput()
    }
  }
  func stop() {
    if let listener {
      for (id, var address) in watched {
        AudioObjectRemovePropertyListenerBlock(id, &address, .main, listener)
      }
    }
    listener = nil
    watched = []
  }
}

struct BlockRules: Codable, Equatable {
  var songs = [String: String]()
  var artists = Set<String>()
  func blocks(_ song: Song) -> Bool { songs[song.id] != nil || artists.contains(song.artist) }
}
struct ContinuitySettings: View {
  @Environment(Player.self) var player
  var body: some View {
    @Bindable var player = player
    Section("连续播放") {
      Toggle("连播失败时跳到下一首", isOn: $player.skipErrors).setting(.skip)
      Toggle(
        "输出设备切换或断开时暂停",
        isOn: Binding(
          get: { player.outputs.pauseOnChange },
          set: {
            player.outputs.pauseOnChange = $0
            UserDefaults.standard.set($0, forKey: "pauseOnChange")
          })
      ).setting(.devicePause)
      Text("手动点播会提示错误。连播最多尝试三首，避免在音源失效时反复请求。").font(.callout).foregroundStyle(.secondary)
      DisclosureGroup("自动跳过的歌曲与艺人") {
        if player.blocks.songs.isEmpty && player.blocks.artists.isEmpty {
          Text("尚未屏蔽任何歌曲或艺人。").foregroundStyle(.secondary)
        }
        ForEach(player.blocks.songs.keys.sorted(), id: \.self) { key in
          HStack {
            Text(player.blocks.songs[key] ?? "")
            Spacer()
            Button("解除屏蔽") { player.blocks.songs[key] = nil }
          }
        }
        ForEach(player.blocks.artists.sorted(), id: \.self) { artist in
          HStack {
            Text(artist)
            Spacer()
            Button("解除屏蔽") { player.blocks.artists.remove(artist) }
          }
        }
      }.setting(.blocks)
    }
  }
}
