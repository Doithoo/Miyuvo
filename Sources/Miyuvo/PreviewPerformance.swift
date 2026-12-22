#if DEBUG
  import AppKit
  import AVFoundation
  import MetalKit

  @MainActor enum PreviewPerformance {
    static var reopen: (() -> Void)?
    private static var running = false
    // Repeatable, muted window benchmark. Keep it behind both the preview and debug guards.
    private static func playback(_ library: Library, _ player: Player) async throws {
      let file = library.root.appending(path: "tone.wav")
      do {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let audio = try AVAudioFile(forWriting: file, settings: format.settings)
        let data = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100)!
        data.frameLength = data.frameCapacity
        for channel in 0...1 {
          for i in 0..<44100 {
            let t = Double(i) * .pi * 2 / 44100
            let bass = sin(t * (channel == 0 ? 110 : 165))
            let treble = sin(t * (channel == 0 ? 2200 : 3300))
            data.floatChannelData![channel][i] = Float(0.04 * (bass + treble) * (1 + sin(4 * t)))
          }
        }
        for _ in 0..<60 { try audio.write(from: data) }
      }
      let art = ["moon", "mist", "pool", "piano", "jazz"]
      let rows = try (0..<52).map { i in
        let url = library.root.appending(path: "track-\(i).jpg")
        let source = URL(fileURLWithPath: "Resources/\(art[i % art.count]).jpg")
        try FileManager.default.copyItem(at: source, to: url)
        return Song(
          id: "benchmark-\(i)", name: "晨光 · Morning Light \(i + 1)", artist: "林溪 \(i)",
          album: "日落之前 · Ocean \(i / 5)", art: url.path, duration: 60, url: file, source: "local")
      }
      func stamp(_ text: String) {
        print(text)
        fflush(stdout)
      }
      func cpu() -> Double { Double(clock()) / Double(CLOCKS_PER_SEC) }
      func stats(_ name: String, seconds: Double) async throws {
        let t = CACurrentMediaTime()
        let start = cpu()
        try await Task.sleep(for: .seconds(seconds))
        let load = (cpu() - start) * 100 / (CACurrentMediaTime() - t)
        stamp(
          "CPU \(name) \(String(format: "%.2f", load)) visible=\(player.mainWindowVisible) playing=\(player.playing) level=\(player.pulse.levels().max())"
        )
      }
      func largest(_ view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView, scroll.frame.width > 500 { return scroll }
        for child in view.subviews {
          if let found = largest(child) { return found }
        }
        return nil
      }
      try await Task.sleep(for: .milliseconds(700))
      library.go(.local)
      library.data.recent = CollectionData.recentTracks(rows)
      library.data.likes = rows.enumerated().filter { $0.offset % 7 == 0 }.map(\.element)
      library.data.lists = [Playlist(name: "基准歌单", songs: rows)]
      let records = rows.enumerated().filter { $0.offset % 11 == 0 }.map {
        OfflineTrack(song: $0.element, file: file, bytes: 4_000_000)
      }
      try library.downloads.persist(records)
      player.play(rows)
      try await Task.sleep(for: .milliseconds(1300))
      guard player.playing, player.progress.elapsed > 0, player.visualsVisible else {
        throw Problem("请保持测试窗口可见并检查音频输出及减弱动态效果设置")
      }
      player.lyrics = (0..<25).map {
        Line(id: $0, time: Double($0) * 2.4, text: "风吹过这片海岸，天边浮起白云 \($0)")
      }
      stamp("START \(getpid())")
      if ProcessInfo.processInfo.environment["MIYUVO_MEASURE_LIST"] == "1" {
        library.go(.recent)
        try await Task.sleep(for: .seconds(1))
        guard let view = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 800 })?.contentView,
          let scroll = largest(view), let doc = scroll.documentView,
          library.data.recent.first?.id == player.current?.id
        else { throw Problem("请检查最近播放测试列表") }
        let clip = scroll.contentView
        let top = clip.bounds.minY
        let bottom = doc.bounds.height - clip.bounds.height
        guard bottom > 400 else { throw Problem("列表高度不足") }
        for pass in 0..<8 {
          let onScreen = pass.isMultiple(of: 2)
          clip.scroll(to: NSPoint(x: 0, y: onScreen ? top : bottom))
          scroll.reflectScrolledClipView(clip)
          try await Task.sleep(for: .milliseconds(720))
          let before = player.progress.elapsed
          try await stats(onScreen ? "inside" : "outside", seconds: 2.8)
          let frame = player.pulse.frame(smooth: false)
          guard player.pulse.demand == (onScreen ? .meter : .off),
            onScreen ? frame.bars.max() > 0 : frame.bars == .zero,
            frame.left == .zero, frame.right == .zero
          else { throw Problem("播放标记与可见区域不一致") }
          guard player.mainWindowVisible, player.playing, player.progress.elapsed > before,
            abs(clip.bounds.minY - (onScreen ? top : bottom)) < 4
          else { throw Problem("滚动位置或播放进度异常") }
        }
        return
      }
      if ProcessInfo.processInfo.environment["MIYUVO_MEASURE_BACKGROUND"] == "1" {
        func mainWindow() -> NSWindow? {
          NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }
        }
        func list() -> NSScrollView? { mainWindow()?.contentView.flatMap(largest) }
        func offset() -> Int {
          if library.deferredBrowser { return Int(library.windowOffset?.y ?? -999) }
          return Int(list()?.contentView.bounds.minY ?? -999)
        }
        func hasWater(_ view: NSView) -> Bool {
          if let surface = view as? MTKView { return surface.drawableSize.width > 0 }
          return view.subviews.contains { hasWater($0) }
        }
        func sample(_ stage: String) async throws {
          stamp("MEMORY \(stage)")
          try await stats(stage, seconds: 1.6)
        }
        let env = ProcessInfo.processInfo.environment
        let cycles = min(12, max(1, Int(env["MIYUVO_CYCLES"] ?? "") ?? 4))
        let immersive = env["MIYUVO_STYLE"].flatMap(PulseStyle.init(rawValue:))
        library.go(.likes)
        try await Task.sleep(for: .milliseconds(500))
        library.go(.recent)
        try await Task.sleep(for: .milliseconds(650))
        if let scroll = list() {
          scroll.contentView.scroll(to: NSPoint(x: 0, y: 480))
          scroll.reflectScrolledClipView(scroll.contentView)
        }
        try await Task.sleep(for: .milliseconds(450))
        let original = offset()
        guard original > 100 else { throw Problem("列表未滚动") }
        if let immersive {
          player.pulseStyle = immersive
          library.listening = true
          try await Task.sleep(for: .seconds(1.2))
        }
        try await sample("open")
        for cycle in 1...cycles {
          guard let reopen, let window = mainWindow(),
            let close = window.standardWindowButton(.closeButton)
          else { throw Problem("无法测试主窗口") }
          let elapsed = player.progress.elapsed
          if cycle.isMultiple(of: 2) { window.performClose(nil) } else { close.performClick(nil) }
          try await Task.sleep(for: .milliseconds(950))
          guard mainWindow() == nil, !player.mainWindowVisible, !player.visualsVisible,
            player.playing, player.progress.elapsed > elapsed
          else { throw Problem("后台播放或窗口状态异常") }
          if cycle == 1 {
            try await Task.sleep(for: .seconds(3.1))
            try await sample("playing")
          }
          player.toggle()
          let paused = player.progress.elapsed
          try await Task.sleep(for: .milliseconds(500))
          // Exercise both quick returns and reconstruction after the grace period.
          if cycle > 1 && cycle.isMultiple(of: 2) {
            try await Task.sleep(for: .seconds(3.2))
          }
          if cycle == 1 || cycle == cycles { try await sample("paused-\(cycle)") }
          guard !player.playing, player.progress.elapsed == paused else { throw Problem("暂停进度异常") }
          let start = CACurrentMediaTime()
          reopen()
          for _ in 0..<200 {
            await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
            mainWindow()?.displayIfNeeded()
            if player.mainWindowVisible, let view = mainWindow()?.contentView {
              if immersive == .spatial {
                if hasWater(view) { break }
              } else if library.deferredBrowser || list() != nil { break }
            }
            try await Task.sleep(for: .milliseconds(10))
          }
          let ms = Int((CACurrentMediaTime() - start) * 1000)
          try await Task.sleep(for: .milliseconds(600))
          stamp("REOPEN \(cycle) ms=\(ms) y=\(offset()) expected=\(original)")
          guard mainWindow() != nil, player.mainWindowVisible, library.page == .recent,
            library.listening == (immersive != nil), player.current?.id == rows.first?.id,
            !player.playing, player.progress.elapsed == paused
          else { throw Problem("未恢复播放状态或原页面") }
          if immersive == .spatial, let view = mainWindow()?.contentView, !hasWater(view) {
            throw Problem("未恢复立体水面")
          }
          if abs(offset() - original) > 3 { throw Problem("未恢复浏览位置") }
          player.toggle()
          try await Task.sleep(for: .milliseconds(550))
          guard player.playing, player.progress.elapsed > paused else { throw Problem("恢复播放失败") }
        }
        if immersive != nil {
          library.listening = false
          try await Task.sleep(for: .seconds(1))
          stamp("RESTORE LIST y=\(offset()) expected=\(original)")
          guard !library.deferredBrowser, list() != nil, abs(offset() - original) <= 3,
            player.playing, player.pulse.demand == .off
          else { throw Problem("退出沉浸播放后列表没有恢复") }
        }
        if env["MIYUVO_MEASURE_IDLE"] == "1" {
          guard let window = mainWindow() else { throw Problem("找不到主窗口") }
          player.toggle()
          let paused = player.progress.elapsed
          window.performClose(nil)
          try await Task.sleep(for: .seconds(62))
          try await sample("idle")
          guard mainWindow() == nil, player.contentReleased, !player.localAudioLoaded,
            !player.playing, player.progress.elapsed == paused
          else { throw Problem("后台长暂停时进度异常") }
          player.toggle()
          try await Task.sleep(for: .seconds(1.2))
          guard player.playing, player.progress.elapsed > paused,
            player.progress.elapsed < paused + 2, library.data.plays(rows[0]) == 1
          else { throw Problem("后台长暂停后恢复失败") }
          try await sample("resumed")
        }
        return
      }
      guard let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 800 }),
        let content = window.contentView
      else { throw Problem("找不到基准测试窗口") }
      // Include the first construction, revisits and transitions through unrelated pages.
      player.toggle()
      try await Task.sleep(for: .milliseconds(450))
      for target in [
        Page.recent, .likes, .recent, .local, .recent, .downloads, .recent, .local, .recent,
      ] {
        let previous = library.page
        let start = CACurrentMediaTime()
        library.go(target)
        var times = [Int]()
        for _ in 0..<5 {
          await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
          window.displayIfNeeded()
          times.append(Int((CACurrentMediaTime() - start) * 1000))
          try await Task.sleep(for: .milliseconds(3))
        }
        stamp("SWITCH \(previous.title) → \(target.title) displayMs=\(times)")
        try await Task.sleep(for: .milliseconds(230))
      }
      player.toggle()
      try await stats("recent", seconds: 3)
      guard let scroll = largest(content), let document = scroll.documentView else {
        throw Problem("找不到歌曲列表")
      }
      let clip = scroll.contentView
      let span = min(1800, document.bounds.height - clip.bounds.height)
      guard span > 100 else { throw Problem("歌曲列表高度不足") }
      let origin = clip.bounds.minY
      for pass in 0..<3 {
        var samples = [Double]()
        var gaps = [Double]()
        let start = cpu()
        var previous = CACurrentMediaTime()
        for i in 0..<200 {
          let t = CACurrentMediaTime()
          if i > 0 { gaps.append((t - previous) * 1000) }
          previous = t
          if pass == 2 {
            // Changing the clip directly misses scroll-position binding updates.
            guard
              let wheel = CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                wheel1: (i < 100 ? -1 : 1) * Int32(span / 100), wheel2: 0, wheel3: 0),
              let event = NSEvent(cgEvent: wheel)
            else { throw Problem("无法创建滚轮测试事件") }
            scroll.scrollWheel(with: event)
          } else {
            let y = origin + CGFloat(i < 100 ? i + 1 : 199 - i) * span / 100
            clip.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(clip)
          }
          await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
          window.displayIfNeeded()
          let ms = (CACurrentMediaTime() - t) * 1000
          if i == 99 && clip.bounds.minY - origin < span * 0.65 {
            throw Problem("测试未能滚动歌曲列表")
          }
          samples.append(ms)
          if ms < 16.5 { try await Task.sleep(for: .seconds((16.5 - ms) / 1000)) }
        }
        samples.sort()
        let slow = samples.filter { $0 > 16.67 }.count
        let gap95 = gaps.sorted()[189]
        stamp(
          "SCROLLED \(pass) p95=\(samples[189]) slow=\(slow) cpuMs=\(Int((cpu()-start)*1000)) gap95=\(gap95)"
        )
      }
      try await Task.sleep(for: .milliseconds(550))
      library.listening = true
      try await Task.sleep(for: .milliseconds(1450))
      try await stats("columns", seconds: 5)
      guard player.pulse.demand == .spectrum, player.pulse.frame().left.max() > 0
      else { throw Problem("光柱没有收到频谱") }
      player.pulseStyle = .minimal
      try await Task.sleep(for: .milliseconds(700))
      try await stats("vinyl", seconds: 2.5)
      guard player.pulse.demand == .off else { throw Problem("极简模式仍在分析频谱") }
      player.pulseStyle = .columns
      player.toggle()
      try await Task.sleep(for: .seconds(1))
      try await stats("paused", seconds: 2)
      player.toggle()
      try await Task.sleep(for: .milliseconds(850))
      window.orderOut(nil)
      try await Task.sleep(for: .milliseconds(900))
      try await stats("hidden", seconds: 3)
    }

    static func run(start: Double, library: Library, player: Player) {
      guard library.root != LocalFiles.root, !running else { return }
      running = true
      Task {
        if ProcessInfo.processInfo.environment["MIYUVO_MEASURE_PLAYBACK"] == "1" {
          var status: Int32 = 0
          do {
            try await playback(library, player)
          } catch {
            print(error)
            status = 1
          }
          player.shutdown()
          try? FileManager.default.removeItem(at: library.root)
          exit(status)
        }
        func now() -> Double { Date().timeIntervalSince1970 }
        func metric(_ key: String, _ time: Double) {
          print("BENCH", key, Int((now() - time) * 1000))
        }
        @MainActor func settle() async {
          await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
          NSApp.windows.first { $0.isVisible && $0.frame.width >= 880 }?.displayIfNeeded()
        }
        for _ in 0..<500 {
          if NSApp.windows.contains(where: { $0.isVisible && $0.frame.width >= 880 }) { break }
          try? await Task.sleep(for: .milliseconds(4))
        }
        await settle()
        metric("launchVisible", start)
        let file = library.root.appending(path: "sound.wav")
        do {
          let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
          let audio = try AVAudioFile(forWriting: file, settings: format.settings)
          let data = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 4)!
          data.frameLength = data.frameCapacity
          data.floatChannelData![0].initialize(repeating: 0.02, count: Int(data.frameLength))
          try audio.write(from: data)
        } catch { exit(1) }
        let rows = await LocalFiles.scan([file])
        for _ in 0..<3 {
          let time = now()
          player.play(rows)
          while player.preciseTime <= 0 && now() - time < 2 {
            try? await Task.sleep(for: .milliseconds(3))
          }
          metric("firstRender", time)
          player.clearQueue()
        }
        let songs = (0..<10000).map { i -> Song in
          var song = rows[0]
          song.id = "sample-\(i)"
          song.name = "晨光 \(i)"
          song.album = "Album \(i/10)"
          return song
        }
        let begin = now()
        library.data.local = songs
        library.data.likes = songs
        for _ in 0..<12 { library.like(songs[0]) }
        library.flush()
        metric("write10k", begin)
        let read = now()
        let other = Library(root: library.root)
        metric("reload10k", read)
        guard other.data.local.count == 10000 else { exit(1) }
        for page in [Page.likes, .recent, .likes, .recent, .likes, .recent, .likes] {
          let time = now()
          library.go(page)
          await settle()
          try? await Task.sleep(for: .milliseconds(16))
          await settle()
          metric("switch", time)
        }
        @MainActor func largest(_ view: NSView) -> NSScrollView? {
          if let scroll = view as? NSScrollView, scroll.frame.width > 500 { return scroll }
          for item in view.subviews { if let scroll = largest(item) { return scroll } }
          return nil
        }
        if let view = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 880 })?
          .contentView, let scroll = largest(view)
        {
          let begin = now()
          for i in 0..<60 {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: i * 24))
            scroll.reflectScrolledClipView(scroll.contentView)
            await settle()
          }
          metric("scroll60", begin)
        }
        let search = now()
        let matches = LocalScope.song.results(
          "晨光 8888", collection: library.data, downloads: [], files: [])
        metric("find10k", search)
        guard matches.count == 1 else { exit(1) }
        print("BENCH idle", getpid())
        fflush(stdout)
        try? await Task.sleep(for: .seconds(5))
        player.shutdown()
        exit(0)
      }
    }
  }
#endif
