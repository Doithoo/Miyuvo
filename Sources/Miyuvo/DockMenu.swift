import AppKit

extension Lifecycle {
  // Build a fresh snapshot even when the last window has been closed.
  func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    guard let player else { return nil }
    let menu = NSMenu()
    menu.autoenablesItems = false
    let song = player.current
    if let song {
      menu.addItem(
        withTitle: trackHeading(song, status: player.playbackStatus), action: nil, keyEquivalent: ""
      ).isEnabled = false
      menu.addItem(favoriteItem(song, liked: player.library.liked(song)))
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
    let canSkip = player.canSkip
    menu.addItem(command("下一首", #selector(nextTrack), enabled: canSkip))
    menu.addItem(command("上一首", #selector(previousTrack), enabled: canSkip))
    return menu
  }

  private func trackHeading(_ song: Song, status: String) -> String {
    let title = song.name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    let short = title.count > 18 ? String(title.prefix(17)) + "…" : title
    return short.isEmpty ? status : status + " · " + short
  }

  private func favoriteItem(_ song: Song, liked: Bool) -> NSMenuItem {
    let item = command(liked ? "取消喜欢" : "喜欢", #selector(changeFavorite(_:)))
    item.representedObject = song
    return item
  }

  func statusPlayerMenu() -> NSMenu? {
    guard let player else { return nil }
    let menu = NSMenu()
    menu.appearance = StatusMenu.appearance(
      for: UserDefaults.standard.string(forKey: "appearance"),
      system: NSApplication.shared.effectiveAppearance)
    menu.autoenablesItems = false
    let song = player.current
    if let song {
      menu.addItem(.sectionHeader(title: trackHeading(song, status: player.playbackStatus)))
    }
    menu.addItem(
      command(player.playAction, #selector(togglePlayback), player.playIcon, enabled: song != nil))
    menu.addItem(command("上一首", #selector(previousTrack), "backward.fill", enabled: player.canSkip))
    menu.addItem(command("下一首", #selector(nextTrack), "forward.fill", enabled: player.canSkip))
    menu.addItem(.separator())
    if let song {
      let liked = player.library.liked(song)
      let favorite = favoriteItem(song, liked: liked)
      favorite.image = NSImage(
        systemSymbolName: liked ? "heart.fill" : "heart", accessibilityDescription: nil)
      menu.addItem(favorite)
    }
    let muted = player.volume == 0
    menu.addItem(
      command(
        muted ? "取消静音" : "静音", #selector(toggleMute),
        muted ? "speaker.wave.2.fill" : "speaker.slash.fill"))
    menu.addItem(.separator())
    menu.addItem(command("显示主窗口", #selector(showMainWindow), "macwindow"))
    let floating = player.panels.miniVisible
    menu.addItem(
      command(
        floating ? "关闭迷你播放器" : "迷你播放器", #selector(toggleMini), "pip"))
    let lyrics = player.panels.lyricsVisible
    menu.addItem(
      command(
        lyrics ? "隐藏桌面歌词" : "显示桌面歌词", #selector(toggleLyrics),
        lyrics ? "captions.bubble.fill" : "captions.bubble"))
    menu.addItem(.separator())
    menu.addItem(command("设置…", #selector(showPreferences), "gearshape"))
    menu.addItem(command("退出 Miyuvo", #selector(quitPlayer), "power"))
    return menu
  }

  @objc private func toggleMute() { player?.toggleMute() }
  @objc private func toggleMini() { if let player { player.panels.toggleMini(player) } }
  @objc private func toggleLyrics() { if let player { player.panels.toggleLyrics(player) } }
  @objc private func showMainWindow() { statusMenu.openMain?() }
  @objc private func showPreferences() { statusMenu.openSettings?() }
  @objc private func quitPlayer() { NSApp.terminate(nil) }

  private func command(
    _ title: String, _ action: Selector, _ symbol: String? = nil, enabled: Bool = true
  ) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
    if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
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
