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
      UsageCounts.shared.use(.desktop)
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
  var artworkPadding: CGFloat { compact ? 20 : 32 }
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
  }
}

// Keep the saved four presets shared with desktop lyrics, but bound the reading
// size independently of the width of the immersive player.
struct LyricTypography: Equatable {
  let resting: CGFloat
  let current: CGFloat
  let translation: CGFloat
  let spacing: CGFloat

  init(width: CGFloat, preset: Double, translationRatio: Double) {
    let standard = min(20, max(16, (width / 24).rounded()))
    resting = preset == 0.85 ? max(14, (standard * 0.75).rounded()) : (standard * preset).rounded()
    current = (resting * 1.2).rounded()
    translation = max(11, (resting * translationRatio).rounded())
    spacing = max(18, (resting * 1.1).rounded())
  }
}

struct ListeningView<Feedback: View>: View {
  @ViewBuilder let feedback: () -> Feedback
  @Environment(\.activeAccent) private var accent
  @Environment(Library.self) private var lib
  @Environment(Player.self) private var player
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduce
  private var idle: Bool { lib.controlsIdle && !reduce && !NSWorkspace.shared.isVoiceOverEnabled }
  @State private var palette = CoverPalette()
  @State private var reserveLyrics = false
  var body: some View {
    let hasLyrics = player.hasLyrics || reserveLyrics
    VStack(spacing: 0) {
      GeometryReader { geo in
        let layout = ListeningLayout(geo.size, lyrics: hasLyrics)
        HStack(spacing: layout.gap) {
          if let song = player.current {
            record(song, layout)
            if hasLyrics {
              Lyrics(height: layout.lineHeight, width: layout.lines)
                .frame(width: layout.lines, height: layout.lineHeight)
                .id(song.id).transition(.opacity)
            }
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
          .animation(reduce ? nil : .easeInOut(duration: 0.28), value: hasLyrics)
      }.clipped().onContinuousHover { phase in
        if case .active = phase { lib.wakeControls() }
      }.onChange(of: player.playing) { lib.wakeControls() }
        .animation(reduce ? nil : .easeInOut(duration: 0.32), value: player.current?.id)
        .task(id: player.hasLyrics) {
          if player.hasLyrics { UsageCounts.shared.use(.lyrics) }
          // Clearing the old lines and loading the next ones are separate events.
          // Hold the column through the record change, without keeping stale lyrics.
          if !player.hasLyrics && reserveLyrics {
            try? await Task.sleep(for: .milliseconds(550))
            guard !Task.isCancelled else { return }
          }
          reserveLyrics = player.hasLyrics
        }
      feedback()
    }.background {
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
      Button("收起正在播放") { lib.cancelListening() }.keyboardShortcut(.cancelAction).frame(
        width: 0, height: 0
      ).opacity(0)
    }.task(id: [player.current?.art, player.current?.coverSeed]) {
      guard let song = player.current else { return }
      let image = await Cover.load(song.art, pixels: 384)
      guard !Task.isCancelled else { return }
      let seed = song.coverSeed.isEmpty ? song.art : song.coverSeed
      let color = CoverPalette(image, fallback: seed)
      withAnimation(reduce ? nil : .easeInOut(duration: 0.55)) { palette = color }
    }
  }

  private func record(_ song: Song, _ layout: ListeningLayout) -> some View {
    let compact = layout.compact
    let info = [song.artist, song.album].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    return VStack(spacing: 0) {
      ListeningArtwork(art: song.art, seed: song.coverSeed, palette: palette, layout: layout)
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 6) {
          Text(song.name).font(.system(size: compact ? 21 : 27, weight: .bold))
            .lineLimit(compact ? 2 : 1).minimumScaleFactor(0.8).hoverHint(song.name)
          if !info.isEmpty {
            Text(info).font(.system(size: compact ? 13 : 15)).foregroundStyle(.secondary)
              .lineLimit(compact ? 1 : 2).hoverHint(info)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
        HStack(spacing: 4) {
          TrackLikeButton(library: lib, song: song, size: 17)
          if song.supportsDownload { TrackDownloadButton(song: song, size: 17) }
          PlaybackQueueButton()
        }.fixedSize()
          .opacity(idle && player.playing ? 0.045 : 1)
          .animation(reduce ? nil : .easeOut(duration: 0.3), value: idle)
      }
      .padding(.bottom, compact ? 14 : 21)
      if song.live {
        Label("直播", systemImage: "waveform").font(.callout).foregroundStyle(.secondary)
      } else {
        TimelineBar(inMainWindow: true)
      }
      HStack(spacing: max(8, min(34, (layout.controls - 192) / 4))) {
        Glyph("shuffle", player.shuffleAction, 16) { player.shuffle.toggle() }
          .foregroundStyle(player.shuffle ? accent : Color.secondary)
        Glyph("backward.fill", "上一首", compact ? 19 : 21, shortcut: "⌘←") { player.previous() }
          .disabled(!player.canSkip)
        PlayButton(diameter: compact ? 46 : 54, shortcut: "空格").keyboardShortcut(
          .space, modifiers: [])
        Glyph("forward.fill", "下一首", compact ? 19 : 21, shortcut: "⌘→") { player.next() }.disabled(
          !player.canSkip)
        Glyph(player.loop == .one ? "repeat.1" : "repeat", player.loop.hint, 16) {
          player.loop = player.loop.next
        }
        .foregroundStyle(player.loop == .off ? Color.secondary : accent)
      }.frame(maxWidth: .infinity)
        .opacity(idle && player.playing ? 0.045 : 1).animation(
          reduce ? nil : .easeOut(duration: 0.3), value: idle
        )
        .padding(.top, compact ? 12 : 20)
    }.frame(width: layout.controls)
  }
}
struct CoverPalette {
  var ink = Color.indigo
  var light = Color.cyan

  init(_ image: NSImage? = nil, fallback: String? = nil) {
    if image == nil, let fallback {
      let hue = AlbumPrint.hue(for: fallback)
      ink = Color(hue: hue, saturation: 0.55, brightness: 0.65)
      light = Color(
        hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.43, brightness: 0.95)
      return
    }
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
  @State private var scrollActivity = LyricScrollActivity()
  @State private var selected = Set<Int>()
  @State private var hover: Int?
  @AppStorage("translationRatio") private var ratio = 0.72
  private func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }
  let height: CGFloat
  let width: CGFloat
  @Environment(Player.self) var player
  @Environment(\.accessibilityReduceMotion) var reduce
  var body: some View {
    let lines = player.lyrics
    let active = player.mainWindowVisible ? player.activeLine : nil
    let browsing = scrollActivity.browsing
    let canReturn = player.playing && !player.waiting && player.failure == nil && selected.isEmpty
    let gutter = min(20, width * 0.045)
    let typography = LyricTypography(
      width: width, preset: player.words.size, translationRatio: ratio)
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: player.words.alignment.frame.horizontal, spacing: typography.spacing)
        {
          ForEach(lines) { line in
            lyricRow(line, current: active == line.id, typography: typography)
          }
        }.padding(.vertical, height / 2)
          .padding(.trailing, gutter)
          .background(LyricScrollMarker(activity: scrollActivity))
      }.contentMargins(.vertical, 8, for: .scrollIndicators)
        .mask {
          // Fade only the lyrics at the edges. The entire rail must remain readable.
          HStack(spacing: 0) {
            LinearGradient(
              colors: [.clear, .black, .black, .black, .clear], startPoint: .top, endPoint: .bottom)
            Rectangle().frame(width: 18)
              .opacity(scrollActivity.visible ? 1 : 0)
              .animation(
                reduce || scrollActivity.visible ? nil : .easeOut(duration: 0.2),
                value: scrollActivity.visible)
          }
        }
        // Use the outside margin for the scroller, preserving lyric wrapping and centering.
        .padding(.trailing, -gutter)
        .overlay(alignment: .bottom) {
          if browsing {
            Button {
              scrollActivity.returnToCurrent()
            } label: {
              Label("回到当前歌词", systemImage: "waveform")
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 13).frame(height: 30)
            }
            .buttonStyle(ControlButtonStyle(shape: Capsule())).miyuvoGlass(in: Capsule())
            .padding(.bottom, 4)
          }
        }
        .onDisappear { scrollActivity.reset() }
        .onChange(of: canReturn, initial: true) {
          scrollActivity.setReturnAllowed(canReturn)
        }
        .onChange(of: player.current?.id) {
          scrollActivity.reset()
          selected = []
        }
        .onChange(of: CGSize(width: width, height: height)) {
          if !browsing { proxy.scrollTo(active ?? 0, anchor: .center) }
        }
        .onChange(of: typography) {
          if !browsing { proxy.scrollTo(active ?? 0, anchor: .center) }
        }
        .onChange(of: player.words.translation) {
          if !browsing { proxy.scrollTo(active ?? 0, anchor: .center) }
        }
        .onChange(of: browsing || !player.mainWindowVisible ? nil : (active ?? 0), initial: true) { old, target in
          // Resuming the same lyric also changes the target from nil to its row ID.
          guard let target else { return }
          let motion: Animation = old == nil ? .easeOut(duration: 0.22) : .easeInOut(duration: 0.3)
          withAnimation(reduce || !player.visualsVisible || old == target ? nil : motion) {
            proxy.scrollTo(target, anchor: .center)
          }
        }
    }.id(player.current?.id)
  }

  private func lyricRow(_ line: Line, current: Bool, typography: LyricTypography) -> some View {
    let alignment = player.words.alignment
    return Button {
      if NSEvent.modifierFlags.contains(.command) {
        if !selected.insert(line.id).inserted { selected.remove(line.id) }
      } else {
        scrollActivity.returnToCurrent()
        player.seek(max(0, line.time + player.delay))
      }
    } label: {
      VStack(alignment: alignment.frame.horizontal, spacing: 5) {
        // Reserve the full current-line height even when a longer line wraps.
        // Typeset both sizes directly to keep the resting glyphs sharp.
        ZStack(alignment: alignment.frame) {
          Text(line.original).font(.system(size: typography.current, weight: .semibold))
            .hidden().accessibilityHidden(true)
          LyricText(line: line, active: current)
            .font(
              .system(
                size: current ? typography.current : typography.resting,
                weight: current ? .semibold : .regular))
        }
        if player.words.translation, !line.translation.isEmpty {
          Text(line.translation).font(.system(size: typography.translation)).opacity(0.86)
        }
      }.lineSpacing(4)
        .multilineTextAlignment(alignment.text).fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(current ? .primary : .secondary)
        .frame(maxWidth: .infinity, alignment: alignment.frame)
        .padding(.horizontal, 8).contentShape(Rectangle())
    }.buttonStyle(.plain).id(line.id)
      .background(
        selected.contains(line.id) ? Color.accentColor.opacity(0.12) : .clear,
        in: RoundedRectangle(cornerRadius: 6)
      )
      .onHover { hover = $0 ? line.id : nil }
      .overlay(alignment: alignment == .right ? .topLeading : .topTrailing) {
        if hover == line.id, !scrollActivity.visible {
          Text(clock(line.time + player.delay)).font(.caption.monospacedDigit()).foregroundStyle(
            .secondary
          ).offset(y: -16).allowsHitTesting(false)
        }
      }
      .contextMenu {
        Button("收藏这句歌词") {
          if let song = player.current {
            player.library.bookmark(song, time: max(0, line.time + player.delay), text: line.text)
          }
        }
        Divider()
        Button("复制这句歌词") { copy(line.text) }
        Button("复制所选歌词") {
          copy(
            player.lyrics.filter { selected.contains($0.id) }.map(\.text).joined(separator: "\n"))
          selected = []
        }.disabled(selected.isEmpty)
      }
  }
}
