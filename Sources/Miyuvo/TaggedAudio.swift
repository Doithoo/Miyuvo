import AVFoundation
import AppKit
import UniformTypeIdentifiers

enum TaggedAudio {
  static func write(_ song: Song, from source: URL, to destination: URL) async throws {
    guard source.isFileURL, destination.isFileURL,
      !FileManager.default.fileExists(atPath: destination.path)
    else { throw Problem("请另选新的文件名，原文件会保留。") }
    if source.pathExtension.lowercased() == "mp3" {
      try await mp3(song, from: source, to: destination)
      return
    }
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
  static func mp3(_ song: Song, from source: URL, to destination: URL) async throws {
    func size(_ n: Int) -> Data { Data([21, 14, 7, 0].map { UInt8((n >> $0) & 127) }) }
    var tags = Data()
    for (tag, text) in [
      ("TIT2", song.name), ("TPE1", song.artist), ("TALB", song.album), ("TPE2", song.albumOwner),
      ("TCON", song.genre ?? ""), ("TRCK", song.trackNumber.map(String.init) ?? ""),
      ("TDRC", song.releaseYear.map(String.init) ?? ""),
    ] where !text.isEmpty {
      let bytes = Data([3]) + Data(text.prefix(4096).utf8)
      tags += Data(tag.utf8) + size(bytes.count) + Data([0, 0]) + bytes
    }
    let temp = destination.deletingLastPathComponent().appending(path: UUID().uuidString + ".mp3")
    defer { try? FileManager.default.removeItem(at: temp) }
    try (Data([73, 68, 51, 4, 0, 0]) + size(tags.count) + tags).write(
      to: temp, options: .withoutOverwriting)
    let input = try FileHandle(forReadingFrom: source)
    defer { try? input.close() }
    let head = try input.read(upToCount: 10) ?? Data()
    var offset: UInt64 = 0
    if head.count == 10, head.prefix(3) == Data("ID3".utf8) {
      guard head.suffix(4).allSatisfy({ $0 < 128 }) else { throw Problem("无法读取原标签。") }
      offset = 10 + head.suffix(4).reduce(0) { $0 * 128 + UInt64($1) }
      if head[3] == 4 && head[5] & 16 != 0 { offset += 10 }
    }
    try input.seek(toOffset: offset)
    let output = try FileHandle(forWritingTo: temp)
    try output.seekToEnd()
    while let chunk = try input.read(upToCount: 262144), !chunk.isEmpty {
      try Task.checkCancellation()
      try output.write(contentsOf: chunk)
    }
    try output.close()
    let seconds = try await AVURLAsset(url: temp).load(.duration).seconds
    guard seconds.isFinite, seconds > 0, Player.matchesDuration(seconds, expected: song.duration)
    else { throw Problem("副本音频时长校验失败。") }
    try FileManager.default.moveItem(at: temp, to: destination)
  }
  @MainActor static func save(_ track: OfflineTrack, library: Library) {
    let dialog = NSSavePanel()
    let mp3 = track.file.pathExtension.lowercased() == "mp3"
    dialog.allowedContentTypes = mp3 ? [.mp3] : [.mpeg4Audio]
    dialog.nameFieldStringValue =
      DownloadOptions.safe(track.song.name) + " - 含标签." + (mp3 ? "mp3" : "m4a")
    guard dialog.runModal() == .OK, let url = dialog.url else { return }
    Task {
      do {
        try await write(track.song, from: track.file, to: url)
        NSWorkspace.shared.activateFileViewerSelecting([url])
      } catch { library.notice = error.localizedDescription }
    }
  }
}
