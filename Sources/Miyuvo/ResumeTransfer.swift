import CryptoKit
import Foundation

/// Keep the system's opaque resume envelope out of library exports and backups.
final class ResumeTransfer: @unchecked Sendable {
  private let lock = NSLock()
  private var active: URLSessionDownloadTask?
  private var stopped = false
  private var discarded = false
  let folder: URL
  let id: String
  init(folder: URL, id: String) {
    self.folder = folder
    self.id = id
  }
  static func digest(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
  }
  var file: URL { folder.appending(path: Self.digest(id)) }
  struct Snapshot: Codable {
    let binding: String
    let data: Data
  }
  private var binding = ""
  func stop(discard: Bool) {
    lock.lock()
    stopped = true
    discarded = discard
    let task = active
    if discard { try? FileManager.default.removeItem(at: file) }
    lock.unlock()
    if discard {
      task?.cancel()
    } else {
      task?.cancel(byProducingResumeData: { [self] data in
        guard let data else { return }
        lock.lock()
        defer { lock.unlock() }
        guard !discarded else { return }
        try? FileManager.default.createDirectory(
          at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let bytes = try? PropertyListEncoder().encode(Snapshot(binding: binding, data: data)) {
          try? bytes.write(to: file, options: .atomic)
          try? FileManager.default.setAttributes(
            [.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
      })
    }
  }
  func fetch(
    session: URLSession, url: URL, quality: String, delegate: URLSessionDownloadDelegate,
    allowResume: Bool
  ) async throws -> (URL, URLResponse) {
    try await withCheckedThrowingContinuation { reply in
      lock.lock()
      defer { lock.unlock() }
      guard !stopped else {
        reply.resume(throwing: CancellationError())
        return
      }
      binding = Self.digest(url.absoluteString + "\n" + quality)
      let done: @Sendable (URL?, URLResponse?, Error?) -> Void = { temp, response, error in
        if let error {
          reply.resume(throwing: error)
          return
        }
        guard let temp, let response else {
          reply.resume(throwing: URLError(.badServerResponse))
          return
        }
        let path = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        do {
          try FileManager.default.moveItem(at: temp, to: path)
          reply.resume(returning: (path, response))
        } catch { reply.resume(throwing: error) }
      }
      let task: URLSessionDownloadTask
      if allowResume, let bytes = try? Data(contentsOf: file),
        let saved = try? PropertyListDecoder().decode(Snapshot.self, from: bytes),
        saved.binding == binding
      {
        task = session.downloadTask(withResumeData: saved.data, completionHandler: done)
      } else {
        task = session.downloadTask(
          with: URLRequest(url: url, timeoutInterval: 65), completionHandler: done)
      }
      try? FileManager.default.removeItem(at: file)
      active = task
      task.delegate = delegate
      task.resume()
    }
  }
}
