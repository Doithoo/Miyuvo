import AVFoundation

/// Owns the loader as long as its player is waiting for promotion.
@MainActor final class StreamBuffer {
  let player = AVPlayer()
  let url: URL
  let loader: AudioLoader?
  let expected: Double
  private var observer: NSKeyValueObservation?
  init(_ url: URL, device: String?, muted: Bool, expected: Double) {
    self.url = url
    self.expected = expected
    let route = AppNetwork.shared.route
    loader = route.mode == .system || url.isFileURL ? nil : AudioLoader(url: url, route: route)
    let item = AVPlayerItem(asset: loader?.asset ?? AVURLAsset(url: url))
    item.preferredForwardBufferDuration = 6
    player.isMuted = muted
    player.volume = 0
    player.audioOutputDeviceUniqueID = device
    player.replaceCurrentItem(with: item)
    observer = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      Task { @MainActor in
        guard let self, item.status == .readyToPlay, self.player.currentItem === item,
          self.player.rate == 0
        else { return }
        self.player.preroll(atRate: 1) { _ in }
        self.observer = nil
      }
    }
  }
  func blend(outgoing: AVPlayer, seconds: Double, volume: Float, speed: Float, remaining: Double) {
    guard remaining <= seconds, remaining > 0, let item = player.currentItem,
      item.status == .readyToPlay, item.duration.seconds.isFinite,
      item.duration.seconds > seconds * 2,
      Player.matchesDuration(item.duration.seconds, expected: expected),
      !item.isPlaybackBufferEmpty, outgoing.timeControlStatus == .playing
    else {
      outgoing.volume = volume
      player.pause()
      return
    }
    if player.rate != speed { player.rate = speed }
    let fraction =
      player.timeControlStatus == .playing ? max(0, min(1, 1 - remaining / seconds)) : 0
    outgoing.volume = volume * Float(1 - fraction)
    player.volume = volume * Float(fraction)
  }
  func cancel() {
    observer = nil
    player.cancelPendingPrerolls()
    player.pause()
    player.replaceCurrentItem(with: nil)
    loader?.stop()
  }
}
