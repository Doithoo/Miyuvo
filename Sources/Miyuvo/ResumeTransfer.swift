import CryptoKit
import Foundation

/// Keep the system's opaque resume envelope out of library exports and backups.
final class ResumeTransfer: @unchecked Sendable {
  static let byteLimit: Int64 = 512 * 1024 * 1024
  private let lock = NSLock()
  private var observation: NSKeyValueObservation?
  private var exceededLimit = false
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
  private var resumed = false
  var usedResume: Bool {
    lock.lock()
    defer { lock.unlock() }
    return resumed
  }

  // A rapid pause/continue may outlive URLSession’s resume-data callback.
  func retire() {
    lock.lock()
    discarded = true
    lock.unlock()
  }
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
    session: URLSession, url: URL, quality: String, allowResume: Bool, sourceID: String? = nil,
    progress: @escaping @Sendable (Double) -> Void = { _ in }
  ) async throws -> (URL, URLResponse) {
    try await withCheckedThrowingContinuation { reply in
      lock.lock()
      defer { lock.unlock() }
      guard !stopped else {
        reply.resume(throwing: CancellationError())
        return
      }
      let key = url.absoluteString + "\n" + quality
      binding = Self.digest(sourceID.map { key + "\n" + $0 } ?? key)
      resumed = false
      exceededLimit = false
      let done: @Sendable (URL?, URLResponse?, Error?) -> Void = { [self] temp, response, error in
        lock.lock()
        let tooLarge = exceededLimit
        let token = observation
        observation = nil
        active = nil
        lock.unlock()
        token?.invalidate()
        if tooLarge {
          reply.resume(throwing: Problem("音频超过单文件 512 MB 的下载上限。"))
          return
        }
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
        resumed = true
        try? FileManager.default.removeItem(at: file)
        task = session.downloadTask(withResumeData: saved.data, completionHandler: done)
      } else {
        task = session.downloadTask(
          with: URLRequest(url: url, timeoutInterval: 65), completionHandler: done)
      }
      // A different source may still need the saved data later in this job.
      active = task
      // Completion-handler downloads do not reliably deliver didWriteData.
      // Observe the concrete task, including requests created from resume data.
      observation = task.observe(\.countOfBytesReceived, options: [.new]) { [weak self] task, _ in
        let received = task.countOfBytesReceived
        let total = task.countOfBytesExpectedToReceive
        if received > Self.byteLimit || total > Self.byteLimit {
          guard let self else { return }
          self.lock.lock()
          self.exceededLimit = true
          self.lock.unlock()
          task.cancel()
        } else if total > 0 {
          progress(min(0.99, Double(received) / Double(total)))
        }
      }
      task.resume()
    }
  }
}
