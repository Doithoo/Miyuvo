import SwiftUI

struct BottomBar: View {
  @Environment(\.activeAccent) private var accent
  @Environment(Library.self) var lib
  @Environment(Player.self) var player
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var coverHovered = false

  var body: some View {
    HStack(spacing: 10) {
      transport.frame(width: 158).padding(.trailing, 6)
      nowPlaying.frame(maxWidth: .infinity)
      if let song = player.current {
        HStack(spacing: 5) {
          TrackLikeButton(library: lib, song: song, size: 14)
          if song.supportsDownload { TrackDownloadButton(song: song) }
        }.fixedSize()
      }
      PlaybackTools(immersive: false).fixedSize(horizontal: true, vertical: false)
    }.padding(.horizontal, 14).frame(height: Layout.playerHeight)
      .miyuvoGlass(Layout.playerHeight / 2)
  }

  private var transport: some View {
    HStack(spacing: 3) {
      Glyph("shuffle", player.shuffleAction, 13) { player.shuffle.toggle() }
        .foregroundStyle(player.shuffle ? accent : Color(nsColor: .secondaryLabelColor))
      Glyph("backward.fill", "上一首", 15, shortcut: "⌘←") { player.previous() }.disabled(
        !player.canSkip)
      Button {
        player.toggle()
      } label: {
        ZStack {
          if player.waiting {
            CancelLoadingMark(size: 22)
          } else {
            Image(systemName: player.playIcon)
              .font(.system(size: 20, weight: .semibold))
              .offset(x: player.playing ? 0 : 1)
          }
        }.frame(width: 32, height: 36).contentShape(Rectangle())
      }.buttonStyle(ArtworkButton()).modifier(ControlHover()).disabled(player.current == nil)
        .controlHint(player.playAction, shortcut: "空格")
      Glyph("forward.fill", "下一首", 15, shortcut: "⌘→") { player.next() }.disabled(
        !player.canSkip)
      Glyph(player.loop == .one ? "repeat.1" : "repeat", player.loop.hint, 13) {
        player.loop = player.loop.next
      }
      .foregroundStyle(player.loop == .off ? Color(nsColor: .secondaryLabelColor) : accent)
    }
  }

  @ViewBuilder private var nowPlaying: some View {
    if let song = player.current {
      HStack(spacing: 10) {
        Button {
          lib.listening = true
        } label: {
          Cover(song.art, 6, seed: song.coverSeed).frame(width: 36, height: 36)
            .overlay {
              RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.37))
                .overlay {
                  Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.24), radius: 1, y: 1)
                }
                .opacity(coverHovered ? 1 : 0)
                .animation(reduceMotion ? nil : Design.hover, value: coverHovered)
                .allowsHitTesting(false).accessibilityHidden(true)
            }
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.black.opacity(0.06)))
            .contentShape(Rectangle())
        }.buttonStyle(ArtworkButton()).onHover { coverHovered = $0 }
          .onChange(of: lib.listening) { coverHovered = false }
          .controlHint("展开正在播放与歌词")
          .modifier(PlaybackDetailsMenu())
        VStack(spacing: 1) {
          Button {
            lib.listening = true
          } label: {
            let title = Text(song.name).font(.system(size: 13, weight: .semibold))
            ViewThatFits(in: .horizontal) {
              if !song.artist.isEmpty {
                HStack(spacing: 5) {
                  title
                  Text("·").foregroundStyle(.secondary)
                  Text(song.artist).font(.system(size: 12)).foregroundStyle(.secondary)
                }.fixedSize()
              }
              title
            }.lineLimit(1).frame(maxWidth: .infinity).contentShape(Rectangle())
          }.buttonStyle(.plain).hoverHint(
            ["展开正在播放与歌词", song.name, song.artist, player.route].filter { !$0.isEmpty }.joined(
              separator: " · ")
          )
          .modifier(PlaybackDetailsMenu())
          if song.live {
            Label("直播", systemImage: "waveform").font(.system(size: 10, weight: .medium))
              .foregroundStyle(.secondary).frame(height: 16)
          } else {
            TimelineBar(compact: true, inMainWindow: true)
          }
        }
      }
    } else {
      Image(systemName: "waveform").font(.system(size: 22, weight: .semibold)).foregroundStyle(
        .secondary
      )
      .accessibilityLabel("尚未播放")
    }
  }
}

private struct PlaybackDetailsMenu: ViewModifier {
  @Environment(Player.self) private var player
  @Environment(Library.self) private var library
  @State private var presented = false

  func body(content: Self.Content) -> some View {
    content.contextMenu {
      Text(player.origin)
      Divider()
      Button {
        presented = true
      } label: {
        Label("播放信息与诊断…", systemImage: "info.circle")
      }
    }
    .accessibilityAction(named: "播放信息与诊断") { presented = true }
    .popover(isPresented: $presented) { PlaybackInformation() }
    .onChange(of: library.listening) { presented = false }
  }
}

struct PlaybackQueueButton: View {
  @Environment(\.activeAccent) private var accent
  @Environment(Library.self) private var lib

  var body: some View {
    Glyph("list.bullet", lib.queueAction, 17, shortcut: "⌘4") { lib.toggleQueue() }
      .foregroundStyle(lib.showingQueue ? accent : Color(nsColor: .secondaryLabelColor))
  }
}

struct PlaybackTools: View {
  @Environment(\.activeAccent) private var accent
  @Environment(Player.self) private var player
  let immersive: Bool
  @Environment(Library.self) private var library
  @State private var barVolume = false
  private var secondary: Color { Color(nsColor: .secondaryLabelColor) }

  var body: some View {
    HStack(spacing: 5) {
      if immersive {
        PulseControls()
        if player.hasLyrics { LyricControls().id(player.current?.id) }
        volume
        if let rate = player.listeningSpeedIndicator {
          Text(rate).font(.system(size: 11, weight: .medium)).monospacedDigit()
            .foregroundStyle(.secondary).accessibilityHidden(true)
        }
        if player.sleepActive {
          Image(systemName: "moon.fill").font(.system(size: 10))
            .foregroundStyle(.secondary).accessibilityHidden(true)
        }
        playbackOptionsMenu
      } else {
        PlaybackQueueButton()
        Divider().frame(height: 16).padding(.horizontal, 2)
        sleepMenu
        if player.current?.live != true { speedMenu }
        volume
      }
    }
  }

  private var playbackOptionsMenu: some View {
    let desktop = player.panels.lyricsVisible
    let hint = player.listeningOptionsHint
    // AppKit otherwise describes this symbol as “Edit” on the native menu button.
    let size = Design.listeningToolSize
    let symbol = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: hint)?
      .withSymbolConfiguration(.init(pointSize: size, weight: .regular))
    return Menu {
      if player.current?.live != true {
        Menu {
          speedChoices
        } label: {
          Label("播放速度 · " + player.speedLabel, systemImage: "speedometer")
        }
      }
      Menu {
        sleepChoices
      } label: {
        Label(player.sleepHint, systemImage: player.sleepActive ? "moon.fill" : "moon")
      }
      Divider()
      Button {
        player.panels.toggleLyrics(player)
      } label: {
        Label(
          desktop ? "隐藏桌面歌词" : "显示桌面歌词",
          systemImage: desktop ? "captions.bubble.fill" : "captions.bubble")
      }
    } label: {
      (symbol.map(Image.init(nsImage:)) ?? Image(systemName: "slider.horizontal.3"))
        .font(.system(size: size, weight: .regular))
        .frame(width: 29, height: 29).contentShape(Rectangle())
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 29, height: 29)
      .contentShape(Rectangle()).tint(Design.listeningToolColor)
      .modifier(ControlHover()).controlHint(hint)
  }

  @ViewBuilder private var sleepChoices: some View {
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
  }

  private var sleepMenu: some View {
    Menu {
      sleepChoices
    } label: {
      Image(systemName: player.sleepActive ? "moon.fill" : "moon")
        .font(.system(size: 14))
        .frame(width: 28, height: 28).contentShape(Rectangle())
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 28, height: 28)
      .contentShape(Rectangle())
      .tint(player.sleepActive ? accent : secondary)
      .modifier(ControlHover()).controlHint(player.sleepHint)
  }

  private var speedChoices: some View {
    @Bindable var player = player
    return Picker("播放速度", selection: $player.speed) {
      ForEach(Player.speeds, id: \.self) { speed in
        Text(String(format: "%g×", speed)).tag(speed)
      }
    }.pickerStyle(.inline).labelsHidden()
  }

  private var speedMenu: some View {
    Menu {
      speedChoices
    } label: {
      Text(player.speedLabel)
        .font(.system(size: 12, weight: .medium)).monospacedDigit()
        .foregroundStyle(player.speed == 1 ? secondary : accent)
        .frame(width: 38, height: 28).contentShape(Rectangle())
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 38, height: 28)
      .contentShape(Rectangle())
      .tint(player.speed == 1 ? secondary : accent)
      .modifier(ControlHover()).controlHint("播放速度 · " + player.speedLabel)
  }

  private var volume: some View {
    @Bindable var player = player
    let presented = immersive ? library.presentation(.volume) : $barVolume
    let size = immersive ? Design.listeningToolSize : 16
    let tint = presented.wrappedValue ? accent : Design.listeningToolColor
    return Glyph(
      volumeIcon, "音量 \(player.volumePercent) · 滚轮调节，点击展开", size,
      weight: immersive ? .regular : .medium
    ) {
      presented.wrappedValue.toggle()
    }
    .foregroundStyle(immersive || presented.wrappedValue ? tint : secondary)
    .background(VolumeWheel(player: player))
    .popover(isPresented: presented, arrowEdge: immersive ? .bottom : .top) {
      HStack(spacing: 9) {
        Glyph(volumeIcon, player.volume == 0 ? "取消静音" : "静音", 14) { player.toggleMute() }
        Slider(value: $player.volume, in: 0...1).frame(width: 120).accessibilityLabel("音量")
        Text(player.volumePercent).monospacedDigit().font(.caption).frame(
          width: 35)
      }.padding(12).background(VolumeWheel(player: player, showsHint: false))
    }
    .contextMenu { Button(player.volume == 0 ? "取消静音" : "静音") { player.toggleMute() } }
    .onChange(of: library.listening) { barVolume = false }
  }
  private var volumeIcon: String {
    if player.volume == 0 { return "speaker.slash.fill" }
    let waves = player.volume < 0.35 ? 1 : player.volume < 0.75 ? 2 : 3
    return "speaker.wave.\(waves).fill"
  }
}

struct CancelLoadingMark: View {
  let size: CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduce
  @State private var spinning = false
  var body: some View {
    Image(systemName: "stop.fill").font(.system(size: size * 0.46))
      .frame(width: size, height: size)
      .overlay {
        Circle().trim(from: 0.04, to: 0.81)
          .stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
          .rotationEffect(.degrees(spinning && !reduce ? 360 : 0))
          .animation(
            reduce ? nil : .linear(duration: 1.1).repeatForever(autoreverses: false),
            value: spinning)
      }.onAppear { spinning = true }.accessibilityHidden(true)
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
          Group {
            if player.waiting {
              CancelLoadingMark(size: diameter * 0.66)
            } else {
              Image(systemName: player.playIcon)
                .font(.system(size: diameter * 0.42, weight: .bold))
                .offset(x: player.playing ? 0 : 1)
            }
          }.foregroundStyle(Color(nsColor: .textBackgroundColor))
        }
    }.buttonStyle(ArtworkButton()).disabled(player.current == nil)
      .controlHint(player.playAction, shortcut: shortcut)
  }
}

struct TimelineBar: View {
  @Environment(Player.self) var player
  var compact = false
  var inMainWindow = false
  @State private var scrub: Double?
  var body: some View {
    let total = player.progress.duration
    let hidden = inMainWindow && !player.mainWindowVisible
    return HStack(spacing: compact ? 6 : 10) {
      Text(clock(scrub ?? (hidden ? 0 : player.progress.displaySecond))).fixedSize()
      TimelineTrack(compact: compact, hidden: hidden, total: total, scrub: $scrub)
      Text(player.current?.live == true ? "直播" : clock(total)).fixedSize()
    }.font(.system(size: compact ? 10 : 11)).monospacedDigit().foregroundStyle(.secondary)
  }
}

private struct TimelineTrack: View {
  @Environment(Player.self) private var player
  let compact: Bool
  let hidden: Bool
  let total: Double
  @Binding var scrub: Double?

  var body: some View {
    let time = scrub ?? (hidden ? 0 : player.progress.elapsed)
    return GeometryReader { geo in
      let fraction = total > 0 ? max(0, min(1, time / total)) : 0
      let played = fraction * geo.size.width
      ZStack(alignment: .leading) {
        Capsule().fill(.primary.opacity(0.15)).frame(height: compact ? 3 : 4)
        Capsule().fill(.primary.opacity(0.8)).frame(width: played, height: compact ? 3 : 4)
        if scrub != nil {
          Circle().fill(.primary).frame(width: 10, height: 10).offset(x: played - 5)
        }
      }.frame(height: 16).contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0).onChanged {
            guard geo.size.width > 0 else { return }
            scrub = max(0, min(1, $0.location.x / geo.size.width)) * total
          }.onEnded { _ in
            player.seek(scrub ?? time)
            scrub = nil
          }
        )
        .allowsHitTesting(player.canSeek)
    }.frame(height: 16)
  }
}

struct SourcePanel: View {
  @Environment(\.dismiss) private var close
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("播放音源与导入").font(.title2.bold()).padding(.horizontal, 20).padding(.top, 20)
      Text("Audius 提供在线点播，SomaFM 提供直播电台。").foregroundStyle(.secondary).padding(.horizontal, 20)
        .padding(.top, 6)
      Form { SourceSettings() }.formStyle(.grouped).toggleStyle(.switch)
      HStack {
        Spacer()
        Button("完成") { close() }.keyboardShortcut(.defaultAction)
      }.padding(.horizontal, 20).padding(.bottom, 16)
    }.frame(width: 532, height: 524)
  }
}
