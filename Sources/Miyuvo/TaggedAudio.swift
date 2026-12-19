import AVFoundation
import AppKit
import UniformTypeIdentifiers

enum TaggedAudio {
  static func write(_ song: Song, from source: URL, to destination: URL) async throws {
    guard source.isFileURL, destination.isFileURL,
      !FileManager.default.fileExists(atPath: destination.path)
    else { throw Problem("请另选新的文件名，原文件会保留。") }
    let asset = AVURLAsset(url: source)
    guard
      let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough),
      export.supportedFileTypes.contains(.m4a)
    else { throw Problem("此音频不支持无损封装到 M4A。") }
    let fields: [(AVMetadataIdentifier, String)] = [
      (.iTunesMetadataSongName, song.name), (.iTunesMetadataArtist, song.artist),
      (.iTunesMetadataAlbum, song.album),
    ]
    var tags = try await asset.load(.metadata).filter { entry in
      !fields.contains(where: { $0.0 == entry.identifier && !$0.1.isEmpty })
    }
    for (key, value) in fields where !value.isEmpty {
      let item = AVMutableMetadataItem()
      item.identifier = key
      item.value = value as NSString
      tags.append(item)
    }
    export.metadata = tags
    let tmp = destination.deletingLastPathComponent().appending(
      path: ".miyuvo-\(UUID().uuidString).m4a")
    defer { try? FileManager.default.removeItem(at: tmp) }
    if #available(macOS 15, *) {
      try await export.export(to: tmp, as: .m4a)
    } else {
      export.outputURL = tmp
      export.outputFileType = .m4a
      await export.export()
      if let error = export.error { throw error }
    }
    let result = AVURLAsset(url: tmp)
    let seconds = try await result.load(.duration).seconds
    guard seconds.isFinite, seconds > 0, Player.matchesDuration(seconds, expected: song.duration)
    else { throw Problem("音频长度校验失败。") }
    try FileManager.default.moveItem(at: tmp, to: destination)
  }
  @MainActor static func save(_ track: OfflineTrack, library: Library) {
    let dialog = NSSavePanel()
    dialog.allowedContentTypes = [.mpeg4Audio]
    dialog.nameFieldStringValue = DownloadOptions.safe(track.song.name) + " - 含标签.m4a"
    guard dialog.runModal() == .OK, let url = dialog.url else { return }
    Task {
      do {
        try await write(track.song, from: track.file, to: url)
        NSWorkspace.shared.activateFileViewerSelecting([url])
      } catch { library.notice = error.localizedDescription }
    }
  }
}
