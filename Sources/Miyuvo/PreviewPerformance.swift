#if DEBUG
  import AppKit
  import AVFoundation

  @MainActor enum PreviewPerformance {
    static func run(start: Double, library: Library, player: Player) {
      guard library.root != LocalFiles.root else { return }
      Task {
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
