import SwiftUI

@MainActor @Observable final class FloatingPanels {
  private(set) var lyricsVisible = false
  @ObservationIgnored private var lyrics: NSPanel?
  private(set) var miniVisible = false
  @ObservationIgnored private var mini: NSPanel?
  func toggleMini(_ player: Player) {
    miniVisible.toggle()
    if miniVisible {
      mini = panel(
        "MiniPlayer", size: NSSize(width: 320, height: 176),
        content: CompactPlayer(floating: true).environment(player))
    } else {
      mini?.orderOut(nil)
      mini?.contentView = nil
      mini = nil
    }
  }
  private func panel<V: View>(_ key: String, size: NSSize, content: V) -> NSPanel {
    let p = NSPanel(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    p.isReleasedWhenClosed = false
    p.level = .floating
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    p.isMovableByWindowBackground = true
    p.hidesOnDeactivate = false
    p.isOpaque = false
    p.backgroundColor = .clear
    p.contentView = NSHostingView(rootView: content.frame(width: size.width, height: size.height))
    p.center()
    if key == "DesktopLyrics", let screen = p.screen {
      p.setFrameOrigin(NSPoint(x: p.frame.minX, y: screen.visibleFrame.minY + 45))
    }
    p.setFrameAutosaveName(key)
    p.orderFrontRegardless()
    return p
  }
  func refresh(_ player: Player) {
    guard let lyrics else { return }
    lyrics.ignoresMouseEvents = player.words.locked
    if player.words.hidePaused && !player.playing {
      lyrics.orderOut(nil)
    } else if !lyrics.isVisible {
      lyrics.orderFrontRegardless()
    }
  }
  func toggleLyrics(_ player: Player) {
    lyricsVisible.toggle()
    if lyricsVisible {
      lyrics = panel(
        "DesktopLyrics", size: NSSize(width: 560, height: 98),
        content: DesktopLyrics().environment(player))
      refresh(player)
    } else {
      lyrics?.orderOut(nil)
      lyrics?.contentView = nil
      lyrics = nil
    }
  }
}

private struct DesktopLyrics: View {
  @Environment(Player.self) var player
  @State private var hover = false
  var body: some View {
    let lines = player.hasLyrics ? player.lyrics : []
    let index = player.activeLine
    VStack(spacing: 5) {
      Text(index.map { lines[$0].original } ?? player.current?.name ?? "Miyuvo")
        .font(.system(size: 23 * player.words.size, weight: .semibold)).lineLimit(2)
        .minimumScaleFactor(0.65)
      if let index, player.words.translation, !lines[index].translation.isEmpty {
        Text(lines[index].translation).font(.body).lineLimit(1).opacity(0.8)
      } else if lines.indices.contains((index ?? -1) + 1) {
        Text(lines[(index ?? -1) + 1].original).font(.body).lineLimit(1).opacity(0.7)
      }
    }.multilineTextAlignment(.center).foregroundStyle(.white)
      .padding(.horizontal, 38).frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        .black.opacity(hover && !player.words.locked ? 0.85 : player.words.opacity),
        in: RoundedRectangle(cornerRadius: 22)
      )
      .overlay(alignment: .topTrailing) {
        if hover && !player.words.locked {
          Glyph("xmark", "关闭桌面歌词", 12, shortcut: "⇧⌘L") { player.panels.toggleLyrics(player) }
            .foregroundStyle(
              .white
            ).padding(7)
        }
      }.onHover { hover = $0 }
  }
}

struct ListeningLayout {
  let compact: Bool
  let gap: CGFloat
  let cover: CGFloat
  let controls: CGFloat
  let lines: CGFloat
  let lineHeight: CGFloat
  let lyricSize: CGFloat
  init(_ size: CGSize, lyrics: Bool) {
    let width = max(0, size.width)
    let height = max(0, size.height)
    compact = height < 660 || width < 760
    let margin = min(90, width * 0.063)
    let available = min(1320, max(0, width - margin * 2))
    gap = lyrics ? min(110, width * 0.075) : 0
    let column = lyrics ? (available - gap) * 0.47 : available
    let maxSide = lyrics ? min(554, column) : min(590, available * 0.68)
    let room = max(0, height - (compact ? 206 : 264))
    cover = floor(max(0, min(room, maxSide, height * (lyrics ? 0.58 : 0.51))))
    controls = lyrics ? max(cover, min(350, column)) : min(available, max(cover, 480))
    lines = lyrics ? min(available - gap - controls, 600) : 0
    lineHeight = min(max(0, height - 36), cover + (compact ? 158 : 208))
    lyricSize = max(19, min(31, lines / 17))
  }
}

struct ListeningView: View {
  @Environment(\.activeAccent) private var accent
  @Environment(Library.self) private var lib
  @Environment(Player.self) private var player
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduce
  @State private var palette = CoverPalette()
  var body: some View {
    let hasLyrics = player.hasLyrics
    GeometryReader { geo in
      let layout = ListeningLayout(geo.size, lyrics: hasLyrics)
      HStack(spacing: layout.gap) {
        if let song = player.current {
          record(song, layout, lyrics: hasLyrics, width: geo.size.width)
          if hasLyrics {
            Lyrics(height: layout.lineHeight, fontSize: layout.lyricSize * player.words.size)
              .frame(width: layout.lines, height: layout.lineHeight)
          }
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduce ? nil : .easeInOut(duration: 0.28), value: hasLyrics)
    }.clipped().background {
      let dark = scheme == .dark
      ZStack {
        Color(nsColor: .windowBackgroundColor)
        LinearGradient(
          colors: [
            palette.ink.opacity(dark ? 0.20 : 0.09), palette.light.opacity(dark ? 0.09 : 0.035),
            palette.light.opacity(0),
          ], startPoint: .topLeading, endPoint: .bottomTrailing)
        RadialGradient(
          colors: [palette.light.opacity(dark ? 0.35 : 0.19), palette.light.opacity(0)],
          center: hasLyrics ? UnitPoint(x: 0.25, y: 0.4) : UnitPoint(x: 0.5, y: 0.40),
          startRadius: 0, endRadius: 620)
      }.ignoresSafeArea(edges: .top)
    }.background {
      Button("收起正在播放") { lib.listening = false }.keyboardShortcut(.cancelAction).frame(
        width: 0, height: 0
      ).opacity(0)
    }.task(id: player.current?.art) {
      let image = await Cover.load(player.current?.art ?? "")
      guard !Task.isCancelled else { return }
      let color = CoverPalette(image)
      withAnimation(reduce ? nil : .easeInOut(duration: 0.55)) { palette = color }
    }
  }

  private func record(_ song: Song, _ layout: ListeningLayout, lyrics: Bool, width: CGFloat)
    -> some View
  {
    let compact = layout.compact
    let info = [song.artist, song.album].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    return VStack(spacing: 0) {
      Cover(song.art, min(23, layout.cover * 0.046))
        .frame(width: layout.cover, height: layout.cover)
        .shadow(
          color: .black.opacity(scheme == .dark ? 0.34 : 0.18), radius: layout.cover * 0.055,
          y: layout.cover * 0.032
        )
        .background {
          let span = lyrics ? (layout.controls - layout.cover) / 2 + layout.gap * 0.81 : nil
          CoverMotion(palette: palette, side: layout.cover, lyricSpan: span)
            .frame(width: lyrics ? layout.cover * 1.62 : width, height: layout.cover * 1.62)
        }
        .padding(.bottom, compact ? 20 : 32)
      VStack(alignment: lyrics ? .leading : .center, spacing: 6) {
        Text(song.name).font(.system(size: compact ? 21 : 27, weight: .bold))
          .lineLimit(1).minimumScaleFactor(0.8).hoverHint(song.name)
        if !info.isEmpty {
          Text(info).font(.system(size: compact ? 13 : 15)).foregroundStyle(.secondary)
            .lineLimit(2).multilineTextAlignment(lyrics ? .leading : .center).hoverHint(info)
        }
      }.padding(.trailing, lyrics ? 40 : 0).frame(
        maxWidth: .infinity, alignment: lyrics ? .leading : .center
      )
      .overlay(alignment: .trailing) {
        if lyrics { favorite(song) }
      }
      .padding(.bottom, compact ? 14 : 21)
      if song.live {
        Label("直播", systemImage: "waveform").font(.callout).foregroundStyle(.secondary)
      } else {
        TimelineBar()
      }
      HStack(spacing: max(8, min(34, (layout.controls - 192) / 4))) {
        Glyph("shuffle", player.shuffleAction, 16) { player.shuffle.toggle() }
          .foregroundStyle(player.shuffle ? accent : Color.secondary)
        Glyph("backward.fill", "上一首", compact ? 19 : 21, shortcut: "⌘←") { player.previous() }
        PlayButton(diameter: compact ? 46 : 54, shortcut: "空格").keyboardShortcut(
          .space, modifiers: [])
        Glyph("forward.fill", "下一首", compact ? 19 : 21, shortcut: "⌘→") { player.next() }
        Glyph(player.loop == .one ? "repeat.1" : "repeat", player.loop.hint, 16) {
          player.loop = player.loop.next
        }
        .foregroundStyle(player.loop == .off ? Color.secondary : accent)
      }.frame(maxWidth: .infinity)
        .overlay(alignment: .trailing) { if !lyrics { favorite(song) } }
        .padding(.top, compact ? 12 : 20)
    }.frame(width: layout.controls)
  }
  private func favorite(_ song: Song) -> some View {
    Glyph(lib.liked(song) ? "heart.fill" : "heart", lib.liked(song) ? "取消喜欢" : "喜欢", 17) {
      lib.like(song)
    }
    .foregroundStyle(lib.liked(song) ? Color.primary : Color.secondary)
  }
}
struct CoverPalette {
  var ink = Color.indigo
  var light = Color.cyan

  init(_ image: NSImage? = nil) {
    guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let ctx = CGContext(
        data: nil, width: 6, height: 6, bitsPerComponent: 8, bytesPerRow: 24,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = ctx.data
    else { return }
    ctx.interpolationQuality = .high
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 6, height: 6))
    let samples = data.assumingMemoryBound(to: UInt8.self)
    // Prefer a chromatic region over the grey average of complementary colours.
    let candidates = stride(from: 0, to: 144, by: 4).map { offset -> NSColor in
      let rgb = samples.advanced(by: offset)
      let color = NSColor(
        deviceRed: CGFloat(rgb[0]) / 255, green: CGFloat(rgb[1]) / 255, blue: CGFloat(rgb[2]) / 255,
        alpha: 1)
      return color
    }
    guard
      let color = candidates.max(by: {
        $0.saturationComponent * $0.brightnessComponent < $1.saturationComponent
          * $1.brightnessComponent
      })
    else { return }
    guard color.saturationComponent > 0.08 else {
      ink = .gray
      light = Color(hue: 0.61, saturation: 0.21, brightness: 0.84)
      return
    }
    let hue = color.hueComponent
    let companion = candidates.filter {
      let delta = abs($0.hueComponent - hue)
      return (0.08...0.36).contains(min(delta, 1 - delta)) && $0.saturationComponent > 0.16
    }.max { $0.brightnessComponent < $1.brightnessComponent }
    ink = Color(hue: hue, saturation: min(0.78, color.saturationComponent + 0.12), brightness: 0.76)
    light = Color(
      hue: Double(companion?.hueComponent ?? (hue + 0.095).truncatingRemainder(dividingBy: 1)),
      saturation: 0.53, brightness: 0.95)
  }
}

private struct Lyrics: View {
  let height: CGFloat
  let fontSize: CGFloat
  @Environment(Player.self) var player
  @Environment(\.accessibilityReduceMotion) var reduce
  var body: some View {
    let lines = player.lyrics
    let active = player.activeLine
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: fontSize * 0.88) {
          ForEach(lines) { line in
            Button {
              player.seek(max(0, line.time + player.delay))
            } label: {
              VStack(alignment: .leading, spacing: 5) {
                Text(line.original).font(.system(size: fontSize, weight: .semibold))
                if player.words.translation, !line.translation.isEmpty {
                  Text(line.translation).font(.system(size: fontSize * 0.72)).opacity(0.78)
                }
              }.lineSpacing(4)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(line.id == active ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).id(line.id)
          }
        }.padding(.vertical, height / 2)
      }.scrollIndicators(.hidden)
        .mask(
          LinearGradient(
            colors: [.clear, .black, .black, .black, .clear], startPoint: .top, endPoint: .bottom)
        )
        .onChange(of: height) { _, _ in proxy.scrollTo(active ?? 0, anchor: .center) }
        .onChange(of: active, initial: true) { old, i in
          withAnimation(reduce || old == nil ? nil : .easeInOut(duration: 0.3)) {
            proxy.scrollTo(i ?? 0, anchor: .center)
          }
        }
    }.id(player.current?.id)
      .overlay(alignment: .bottomTrailing) {
        Menu {
          Button(player.words.translation ? "隐藏译文" : "显示译文") { player.words.translation.toggle() }
          Divider()
          Text(String(format: "本曲校准 %+.1f 秒", player.delay))
          Button("提前 0.1 秒") { player.delay -= 0.1 }
          Button("延后 0.1 秒") { player.delay += 0.1 }
          Button("重置校准") { player.delay = 0 }
        } label: {
          Image(systemName: "textformat.size")
        }.menuStyle(.borderlessButton).tint(.secondary).fixedSize().controlHint("歌词显示与时间校准")
      }
  }
}
