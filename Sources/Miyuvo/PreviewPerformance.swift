#if DEBUG
  import AppKit
  import AVFoundation

  @MainActor enum PreviewPerformance {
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
      guard let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 800 }),
        let content = window.contentView
      else { throw Problem("找不到基准测试窗口") }
      library.data.recent = rows
      library.go(.recent)
      player.play(rows)
      try await Task.sleep(for: .milliseconds(1300))
      guard player.playing, player.progress.elapsed > 0, player.visualsVisible else {
        throw Problem("请保持测试窗口可见并检查音频输出及减弱动态效果设置")
      }
      player.lyrics = (0..<25).map {
        Line(id: $0, time: Double($0) * 2.4, text: "风吹过这片海岸，天边浮起白云 \($0)")
      }
      stamp("START \(getpid())")
      try await stats("recent", seconds: 3)
      guard let scroll = largest(content), let document = scroll.documentView else {
        throw Problem("找不到歌曲列表")
      }
      let clip = scroll.contentView
      let span = min(1800, document.bounds.height - clip.bounds.height)
      guard span > 1100 else { throw Problem("歌曲列表高度不足") }
      for pass in 0..<2 {
        var samples = [Double]()
        let start = cpu()
        for i in 0..<200 {
          let t = CACurrentMediaTime()
          clip.scroll(to: NSPoint(x: 0, y: CGFloat(i < 100 ? i + 1 : 199 - i) * span / 100))
          scroll.reflectScrolledClipView(clip)
          await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
          window.displayIfNeeded()
          let ms = (CACurrentMediaTime() - t) * 1000
          samples.append(ms)
          if ms < 16.5 { try await Task.sleep(for: .seconds((16.5 - ms) / 1000)) }
        }
        samples.sort()
        let slow = samples.filter { $0 > 16.67 }.count
        stamp("SCROLLED \(pass) p95=\(samples[189]) slow=\(slow) cpuMs=\(Int((cpu()-start)*1000))")
      }
      try await Task.sleep(for: .milliseconds(550))
      library.listening = true
      try await Task.sleep(for: .milliseconds(1450))
      try await stats("columns", seconds: 5)
      player.pulseStyle = .minimal
      try await Task.sleep(for: .milliseconds(700))
      try await stats("vinyl", seconds: 2.5)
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
      guard library.root != LocalFiles.root else { return }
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
