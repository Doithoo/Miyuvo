import AppKit
import UniformTypeIdentifiers

// Capture the song and its display preferences before the save panel opens.
struct LyricExport {
  enum Format: String, CaseIterable {
    case lrc, txt

    var title: String { self == .lrc ? "同步歌词（.lrc）" : "纯文本（.txt）" }
  }

  let format: Format
  let filename: String
  let text: String

  @MainActor init?(player: Player, format: Format) {
    guard let song = player.current, player.hasLyrics else { return nil }
    self.format = format
    let base = player.library.downloads.options.base(song, group: nil)
    filename = base.lastPathComponent + "." + format.rawValue

    let delay = player.delay
    let translated = player.words.translation
    var output = ""
    for line in player.lyrics {
      let prefix: String
      if format == .lrc {
        // Line.parse already applies the source's offset. Only apply the user's correction here.
        let time = line.time + delay
        guard time.isFinite, let ms = Int64(exactly: (max(0, time) * 1000).rounded()) else {
          continue
        }
        prefix = String(format: "[%02lld:%02lld.%03lld]", ms / 60000, ms / 1000 % 60, ms % 1000)
      } else {
        prefix = ""
      }
      for part in (translated ? line.text : line.original).split(whereSeparator: \.isNewline) {
        output += prefix + part + "\n"
      }
    }
    guard !output.isEmpty else { return nil }
    text = output
  }

  func write(to file: URL) throws {
    guard file.pathExtension.lowercased() == format.rawValue else {
      throw Problem("文件扩展名应为 .\(format.rawValue)。")
    }
    try Data(text.utf8).write(to: file, options: .atomic)
  }

  @MainActor func chooseDestination() async -> URL? {
    let panel = NSSavePanel()
    panel.prompt = "导出"
    panel.message = "导出" + format.title
    // Dynamic types can cause AppKit to append a second extension and reject the filename.
    if let type = UTType(filenameExtension: format.rawValue), !type.isDynamic,
      type.preferredFilenameExtension?.lowercased() == format.rawValue
    {
      panel.allowedContentTypes = [type]
    }
    panel.isExtensionHidden = false
    panel.nameFieldStringValue = filename
    let response: NSApplication.ModalResponse
    if let window = NSApp.mainWindow, window.attachedSheet == nil {
      response = await panel.beginSheetModal(for: window)
    } else {
      response = await panel.begin()
    }
    return response == .OK ? panel.url : nil
  }
}

extension Player {
  func exportLyrics(_ format: LyricExport.Format) {
    guard let snapshot = LyricExport(player: self, format: format) else {
      library.notice = "当前歌曲暂无可导出的歌词。"
      return
    }
    Task {
      guard let file = await snapshot.chooseDestination() else { return }
      do {
        try await Task.detached(priority: .userInitiated) { try snapshot.write(to: file) }.value
      } catch {
        library.notice = "歌词导出失败。" + error.localizedDescription
      }
    }
  }
}
