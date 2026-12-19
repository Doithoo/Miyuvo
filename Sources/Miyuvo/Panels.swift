import SwiftUI

struct BottomBar: View {
  @Environment(Library.self) var lib
  @Environment(Player.self) var player

  var body: some View {
    HStack(spacing: 12) {
      transport.frame(width: 158)
      nowPlaying.frame(maxWidth: .infinity)
      PlaybackTools(immersive: false).frame(width: 158, alignment: .trailing)
    }.padding(.horizontal, 14).frame(height: Layout.playerHeight)
      .miyuvoGlass(Layout.playerHeight / 2)
  }

  private var transport: some View {
    HStack(spacing: 3) {
      Glyph("shuffle", player.shuffleAction, 13) { player.shuffle.toggle() }
        .foregroundStyle(player.shuffle ? Color.miyuvo : Color(nsColor: .secondaryLabelColor))
      Glyph("backward.fill", "上一首", 15, shortcut: "⌘←") { player.previous() }.disabled(
        player.queue.isEmpty)
      Button {
        player.toggle()
      } label: {
        ZStack {
          if player.waiting {
            ProgressView().controlSize(.small)
          } else {
            Image(systemName: player.playing ? "pause.fill" : "play.fill")
              .font(.system(size: 20, weight: .semibold))
              .offset(x: player.playing ? 0 : 1)
          }
        }.frame(width: 32, height: 36).contentShape(Rectangle())
      }.buttonStyle(ArtworkButton()).disabled(player.current == nil)
        .controlHint(player.playAction, shortcut: "空格")
      Glyph("forward.fill", "下一首", 15, shortcut: "⌘→") { player.next() }.disabled(
        player.queue.isEmpty)
      Glyph(player.loop == .one ? "repeat.1" : "repeat", player.loop.hint, 13) {
        player.loop = player.loop.next
      }
      .foregroundStyle(player.loop == .off ? Color(nsColor: .secondaryLabelColor) : .miyuvo)
    }
  }

  @ViewBuilder private var nowPlaying: some View {
    if let song = player.current {
      HStack(spacing: 10) {
        Button {
          lib.listening = true
        } label: {
          Cover(song.art, 6).frame(width: 36, height: 36)
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.black.opacity(0.06)))
        }.buttonStyle(ArtworkButton()).controlHint("展开正在播放与歌词")
        VStack(spacing: 1) {
          Button {
            lib.listening = true
          } label: {
            HStack(spacing: 5) {
              Text(song.name).font(.system(size: 13, weight: .semibold)).layoutPriority(1)
              Text("·").foregroundStyle(.secondary)
              Text(song.artist).font(.system(size: 12)).foregroundStyle(.secondary)
            }.lineLimit(1).frame(maxWidth: .infinity).contentShape(Rectangle())
          }.buttonStyle(.plain).help(
            ["展开正在播放与歌词", song.name, song.artist, player.route].filter { !$0.isEmpty }.joined(
              separator: " · "))
          if song.live {
            Label("直播", systemImage: "waveform").font(.system(size: 10, weight: .medium))
              .foregroundStyle(.secondary).frame(height: 16)
          } else {
            TimelineBar(compact: true)
          }
        }
        Glyph(lib.liked(song) ? "heart.fill" : "heart", lib.liked(song) ? "取消喜欢" : "喜欢", 14) {
          lib.like(song)
        }
        .foregroundStyle(lib.liked(song) ? Color.miyuvo : Color(nsColor: .secondaryLabelColor))
      }
    } else {
      Image(systemName: "waveform").font(.system(size: 22, weight: .semibold)).foregroundStyle(
        .secondary
      )
      .accessibilityLabel("尚未播放")
    }
  }

}

struct PlaybackTools: View {
  @Environment(Library.self) var lib
  @Environment(Player.self) var player
  let immersive: Bool
  @State private var previousVolume = 0.65
  @State private var showVolume = false
  var body: some View {
    @Bindable var player = player
    return HStack(spacing: 5) {
      Menu {
        if player.stopAfterTrack {
          Text("播完这首后停止")
          Button("取消定时") { player.setSleep(minutes: nil) }
          Divider()
        } else if let end = player.sleepEnd {
          Text("将于 " + end.formatted(date: .omitted, time: .shortened) + " 停止")
          Button("取消定时") { player.setSleep(minutes: nil) }
          Divider()
        }
        if player.current?.live == false && !player.stopAfterTrack {
          Button("播完这首停止") { player.stopAtTrackEnd() }
          Divider()
        }
        ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
          Button("\(minutes) 分钟后停止") { player.setSleep(minutes: minutes) }
        }
      } label: {
        Image(systemName: player.sleepEnd == nil && !player.stopAfterTrack ? "moon" : "moon.fill")
          .font(.system(size: 14))
          .foregroundStyle(
            player.sleepEnd == nil && !player.stopAfterTrack
              ? Color(nsColor: .secondaryLabelColor) : Color.miyuvo)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 26)
        .controlHint(player.sleepHint)
      if immersive {
        let desktop = player.panels.lyricsVisible
        Glyph(
          desktop ? "captions.bubble.fill" : "captions.bubble", desktop ? "隐藏桌面歌词" : "显示桌面歌词", 16,
          shortcut: "⇧⌘L"
        ) { player.panels.toggleLyrics(player) }
        .foregroundStyle(desktop ? Color.miyuvo : Color.primary)
      } else {
        Glyph("quote.bubble", "展开正在播放与歌词", 16) { lib.listening = true }.disabled(
          player.current == nil)
      }
      Glyph("list.bullet", "查看播放队列", 17, shortcut: "⌘4") { lib.go(.queue) }
        .foregroundStyle(lib.page == .queue ? Color.miyuvo : Color(nsColor: .labelColor))
      Divider().frame(height: 16).padding(.horizontal, 2)
      Glyph(volumeIcon, "调节音量（\(Int((player.volume * 100).rounded()))%）", 16) {
        showVolume.toggle()
      }
      .popover(isPresented: $showVolume, arrowEdge: immersive ? .bottom : .top) {
        HStack(spacing: 9) {
          Glyph(volumeIcon, player.volume == 0 ? "取消静音" : "静音", 14) { mute() }
          Slider(value: $player.volume, in: 0...1).frame(width: 120).accessibilityLabel("音量")
          Text("\(Int((player.volume*100).rounded()))%").monospacedDigit().font(.caption).frame(
            width: 35)
        }.padding(12)
      }
      .contextMenu { Button(player.volume == 0 ? "取消静音" : "静音") { mute() } }
    }
  }
  private var volumeIcon: String {
    if player.volume == 0 { return "speaker.slash.fill" }
    return player.volume < 0.35
      ? "speaker.wave.1.fill" : player.volume < 0.75 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
  }
  private func mute() {
    if player.volume == 0 {
      player.volume = previousVolume
    } else {
      previousVolume = player.volume
      player.volume = 0
    }
  }
}

struct PlayButton: View {
  var diameter: CGFloat = 38
  var shortcut: String?
  @Environment(Player.self) var player
  var body: some View {
    Button {
      player.toggle()
    } label: {
      Circle().fill(.primary).frame(width: diameter, height: diameter)
        .overlay {
          Image(
            systemName: player.waiting ? "stop.fill" : player.playing ? "pause.fill" : "play.fill"
          )
          .font(.system(size: diameter * 0.42, weight: .bold)).foregroundStyle(
            Color(nsColor: .textBackgroundColor)
          )
          .offset(x: player.playing ? 0 : 1)
        }
        .overlay { if player.waiting { ProgressView().controlSize(.small).offset(x: 30, y: -15) } }
    }.buttonStyle(ArtworkButton()).disabled(player.current == nil)
      .controlHint(player.playAction, shortcut: shortcut)
  }
}

struct TimelineBar: View {
  @Environment(Player.self) var player
  var compact = false
  @State private var scrub: Double?
  var body: some View {
    let total = player.progress.duration
    let time = scrub ?? player.progress.elapsed
    return HStack(spacing: compact ? 6 : 10) {
      Text(clock(time)).fixedSize()
      GeometryReader { geo in
        let fraction = total > 0 ? min(1, time / total) : 0
        ZStack(alignment: .leading) {
          Capsule().fill(.primary.opacity(0.15)).frame(height: compact ? 3 : 4)
          Capsule().fill(.primary.opacity(0.8)).frame(
            width: fraction * geo.size.width, height: compact ? 3 : 4)
          if scrub != nil {
            Circle().fill(.primary).frame(width: 10, height: 10).offset(
              x: fraction * geo.size.width - 5)
          }
        }.frame(height: 16).contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 0).onChanged {
              scrub = max(0, min(1, $0.location.x / geo.size.width)) * total
            }.onEnded { _ in
              player.seek(scrub ?? time)
              scrub = nil
            }
          )
          .allowsHitTesting(total > 0 && player.current?.live != true)
      }.frame(height: 16)
      Text(player.current?.live == true ? "直播" : clock(total)).fixedSize()
    }.font(.system(size: compact ? 10 : 11)).monospacedDigit().foregroundStyle(.secondary)
  }
}

struct SourcePanel: View {
  @Environment(Library.self) var lib
  @Environment(\.dismiss) var close
  var body: some View {
    @Bindable var lib = lib
    return VStack(alignment: .leading, spacing: 15) {
      Text("音源与导入").font(.title2.bold())
      Text("Audius 提供在线点播，SomaFM 提供直播电台。两者均可直接收听。").foregroundStyle(.secondary)
      Divider()
      Text("LX Music").font(.headline)
      Text("从这台 Mac 读取歌单和自定义源，保留 LX 中的原始数据。歌单只包含曲目信息，未缓存的曲目可能需要兼容音源。")
      HStack {
        Button("导入 LX 歌单") { lib.importLX() }
        Button("读取 LX 音源") { lib.importSources() }
        LinkImportButton()
        Button("选择脚本…") {
          let panel = NSOpenPanel()
          panel.allowedContentTypes = [.javaScript, .json]
          if panel.runModal() == .OK, let url = panel.url { lib.importSources(from: url) }
        }
      }
      Divider()
      Toggle("优先使用 LX 本机音频和同步歌词", isOn: $lib.useLXCache)
      Text("只读匹配已有缓存。未命中时尝试 LX 保存的酷我、网易云地址或所选音源。").font(.caption).foregroundStyle(.secondary)
      Text("只启用你信任且有权使用的音源。播放时，脚本可通过网络向第三方发送曲目信息。支持部分 LX 接口。").foregroundStyle(.secondary)
      Picker("自定义音源", selection: $lib.activeID) {
        Text("停用").tag("")
        ForEach(lib.scripts) { s in Text(s.name).tag(s.id) }
      }
      HStack {
        Picker("首选音质", selection: $lib.quality) {
          ForEach(["128k", "320k", "flac", "flac24bit"], id: \.self) { Text($0) }
        }
        if let active = lib.active {
          Button("移除音源") {
            do { try lib.changeScripts(lib.scripts.filter { $0.id != active.id }) } catch {
              lib.notice = error.localizedDescription
            }
          }
        }
      }
      if let notice = lib.notice { Text(notice).foregroundStyle(.red).font(.caption) }
      HStack {
        Text("已导入 \(lib.scripts.count) 个音源").foregroundStyle(.secondary)
        Spacer()
        Button("完成") {
          lib.notice = nil
          close()
        }.keyboardShortcut(.defaultAction)
      }
    }.padding(26).frame(width: 490).fixedSize(horizontal: false, vertical: true)
  }
}
