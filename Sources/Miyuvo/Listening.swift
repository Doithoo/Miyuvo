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
  func toggleLyrics(_ player: Player) {
    lyricsVisible.toggle()
    if lyricsVisible {
      lyrics = panel(
        "DesktopLyrics", size: NSSize(width: 560, height: 98),
        content: DesktopLyrics().environment(player))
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
    let lines = player.lyrics
    let index = Line.active(lines, at: player.progress.elapsed)
    VStack(spacing: 5) {
      Text(index.map { lines[$0].text } ?? player.current?.name ?? "Miyuvo")
        .font(.system(size: 23, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.65)
      if lines.indices.contains((index ?? -1) + 1) {
        Text(lines[(index ?? -1) + 1].text).font(.body).lineLimit(1).opacity(0.7)
      }
    }.multilineTextAlignment(.center).foregroundStyle(.white)
      .padding(.horizontal, 38).frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(.black.opacity(hover ? 0.8 : 0.59), in: RoundedRectangle(cornerRadius: 22))
      .overlay(alignment: .topTrailing) {
        if hover {
          Glyph("xmark", "关闭桌面歌词", 12) { player.panels.toggleLyrics(player) }.foregroundStyle(
            .white
          ).padding(7)
        }
      }.onHover { hover = $0 }
  }
}

struct Details: View {
  @Environment(Player.self) var player
  @Environment(\.dismiss) var dismiss
  @Environment(\.colorScheme) var scheme
  @State private var hue = Color.indigo
  @Environment(\.accessibilityReduceMotion) var reduce
  var body: some View {
    let song = player.current
    let desktop = player.panels.lyricsVisible
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Glyph("chevron.down", "收起") { dismiss() }.keyboardShortcut(.cancelAction)
        Text("正在播放").font(.headline)
        Text(player.route).font(.callout).foregroundStyle(.secondary).lineLimit(1)
        Spacer()
        Button {
          player.panels.toggleLyrics(player)
        } label: {
          Label("桌面歌词", systemImage: desktop ? "captions.bubble.fill" : "captions.bubble")
        }.buttonStyle(.plain).foregroundStyle(desktop ? Color.miyuvo : Color.primary)
      }.padding(.horizontal, 22).frame(height: 56)
      if let song {
        HStack(spacing: 44) {
          VStack(spacing: 9) {
            Cover(song.art, 16).frame(width: 268, height: 268).shadow(
              color: .black.opacity(0.19), radius: 19, y: 10
            ).padding(.bottom, 15)
            Text(song.name).font(.title2.bold()).lineLimit(1)
            Text([song.artist, song.album].filter { !$0.isEmpty }.joined(separator: " · "))
              .lineLimit(1).foregroundStyle(.secondary)
            if !song.live { TimelineBar().padding(.top, 6) }
            HStack(spacing: 24) {
              Glyph("backward.fill", "上一首", 18) { player.previous() }
              PlayButton().keyboardShortcut(.space, modifiers: [])
              Glyph("forward.fill", "下一首", 18) { player.next() }
            }.padding(.top, 4)
          }.frame(width: 300)
          if !player.lyrics.isEmpty { Lyrics().frame(width: 336) }
        }.frame(maxHeight: .infinity).padding(.bottom, 24)
          .overlay(alignment: .bottom) {
            if player.lyrics.isEmpty && !song.live {
              Text(song.local ? "暂无歌词，可在歌曲旁放置同名 .lrc 文件" : "暂无同步歌词").font(.caption).foregroundStyle(
                .secondary
              ).padding(.bottom, 9)
            }
          }
      } else {
        Spacer()
      }
    }.frame(width: 784, height: 536)
      .background {
        let dark = scheme == .dark
        ZStack {
          Color(nsColor: .windowBackgroundColor)
          LinearGradient(
            colors: [hue.opacity(dark ? 0.42 : 0.34), hue.opacity(0.06), hue.opacity(0.2)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        }.ignoresSafeArea()
      }.task(id: song?.art) {
        let image = await Cover.load(song?.art ?? "")
        guard !Task.isCancelled else { return }
        withAnimation(reduce ? nil : .easeInOut(duration: 0.6)) { hue = Self.tint(image) }
      }.onChange(of: song?.id) { _, id in if id == nil { dismiss() } }
  }
  private static func tint(_ image: NSImage?) -> Color {
    guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let ctx = CGContext(
        data: nil, width: 6, height: 6, bitsPerComponent: 8, bytesPerRow: 24,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = ctx.data
    else { return .indigo }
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
    else { return .indigo }
    return Color(
      hue: color.hueComponent, saturation: min(0.8, color.saturationComponent * 1.5),
      brightness: 0.83)
  }
}

private struct Lyrics: View {
  @Environment(Player.self) var player
  @Environment(\.accessibilityReduceMotion) var reduce
  var body: some View {
    let lines = player.lyrics
    let active = Line.active(lines, at: player.progress.elapsed)
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 18) {
          ForEach(lines) { line in
            Button {
              player.seek(line.time)
            } label: {
              Text(line.text).font(.system(size: 21, weight: .semibold)).lineSpacing(4)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(line.id == active ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).id(line.id)
          }
        }.padding(.vertical, 206)
      }.scrollIndicators(.hidden)
        .mask(
          LinearGradient(
            colors: [.clear, .black, .black, .black, .clear], startPoint: .top, endPoint: .bottom)
        )
        .onChange(of: active, initial: true) { old, i in
          withAnimation(reduce || old == nil ? nil : .easeInOut(duration: 0.3)) {
            proxy.scrollTo(i ?? 0, anchor: .center)
          }
        }
    }.id(player.current?.id)
  }
}
