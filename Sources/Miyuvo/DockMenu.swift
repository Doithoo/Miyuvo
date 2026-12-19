import AppKit

extension Lifecycle {
  // Build a fresh snapshot even when the last window has been closed.
  func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    guard let player else { return nil }
    let menu = NSMenu()
    menu.autoenablesItems = false
    let song = player.current
    if let song {
      let status = player.waiting ? "正在加载" : player.playing ? "正在播放" : "已暂停"
      let title = song.name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
      let short = title.count > 18 ? String(title.prefix(17)) + "…" : title
      menu.addItem(
        withTitle: short.isEmpty ? status : status + " · " + short, action: nil, keyEquivalent: ""
      ).isEnabled = false
      let liked = player.library.liked(song)
      let favorite = command(liked ? "取消喜欢" : "喜欢", #selector(changeFavorite(_:)))
      favorite.representedObject = song
      menu.addItem(favorite)
      menu.addItem(.separator())
    }

    let modes = NSMenu(title: "重复播放")
    modes.autoenablesItems = false
    for mode in [LoopMode.off, .all, .one] {
      let item = command(mode == .off ? "关闭" : mode.label, #selector(setRepeat(_:)))
      item.tag = mode.rawValue
      item.state = player.loop == mode ? .on : .off
      modes.addItem(item)
    }
    let repeatItem = NSMenuItem(title: modes.title, action: nil, keyEquivalent: "")
    repeatItem.submenu = modes
    menu.addItem(repeatItem)
    let shuffle = command("随机播放", #selector(toggleShuffle))
    shuffle.state = player.shuffle ? .on : .off
    menu.addItem(shuffle)
    menu.addItem(.separator())
    menu.addItem(command(player.playAction, #selector(togglePlayback), enabled: song != nil))
    let canSkip = song != nil && player.queue.count > 1
    menu.addItem(command("下一首", #selector(nextTrack), enabled: canSkip))
    menu.addItem(command("上一首", #selector(previousTrack), enabled: canSkip))
    return menu
  }

  private func command(_ title: String, _ action: Selector, enabled: Bool = true) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
    item.target = self
    item.isEnabled = enabled
    return item
  }

  @objc private func changeFavorite(_ sender: NSMenuItem) {
    // Playback may advance while the menu is open. Keep the action tied to its title.
    if let song = sender.representedObject as? Song { player?.library.like(song) }
  }
  @objc private func setRepeat(_ sender: NSMenuItem) {
    if let mode = LoopMode(rawValue: sender.tag), player?.loop != mode { player?.loop = mode }
  }
  @objc private func toggleShuffle() { player?.shuffle.toggle() }
  @objc private func togglePlayback() { player?.toggle() }
  @objc private func nextTrack() { player?.next() }
  @objc private func previousTrack() { player?.previous() }
}
