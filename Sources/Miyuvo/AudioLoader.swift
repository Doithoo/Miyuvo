import AVFoundation
import MiyuvoNetwork
import UniformTypeIdentifiers

/// AVPlayer does not share the catalog's URLSession. Serve progressive audio
/// through a per-item session for explicit routes, keeping native playback for
/// local files and the system route. Both delegates use the main queue.
final class AudioLoader: NSObject, AVAssetResourceLoaderDelegate, URLSessionDataDelegate,
  @unchecked Sendable
{
  let asset: AVURLAsset
  private let url: URL
  private var session: URLSession!
  private var requests: [Int: AVAssetResourceLoadingRequest] = [:]
  private var offsets: [Int: Int64] = [:]
  private(set) var failure: String?

  init(url: URL, route: NetworkRoute) {
    self.url = url
    let ext = url.pathExtension.lowercased()
    let suffix = ["mp3", "aac", "flac", "wav", "m4a", "mp4"].contains(ext) ? "." + ext : ""
    asset = AVURLAsset(url: URL(string: "miyuvo-stream://audio/track" + suffix)!)
    super.init()
    asset.resourceLoader.setDelegate(self, queue: .main)
    session = URLSession(configuration: route.configuration(), delegate: self, delegateQueue: .main)
  }

  func stop() {
    requests.removeAll()
    offsets.removeAll()
    session.invalidateAndCancel()
  }

  func resourceLoader(
    _ resourceLoader: AVAssetResourceLoader,
    shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest
  ) -> Bool {
    guard request.request.url == asset.url else { return false }
    var req = URLRequest(url: url, timeoutInterval: 16)
    req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    if let data = request.dataRequest {
      let first = max(data.requestedOffset, data.currentOffset)
      let last = data.requestedOffset.addingReportingOverflow(Int64(data.requestedLength))
      let end =
        data.requestsAllDataToEndOfResource || last.overflow ? "" : String(last.partialValue - 1)
      req.setValue("bytes=\(first)-\(end)", forHTTPHeaderField: "Range")
    }
    let task = session.dataTask(with: req)
    requests[task.taskIdentifier] = request
    task.resume()
    return true
  }

  func resourceLoader(
    _ resourceLoader: AVAssetResourceLoader,
    didCancel request: AVAssetResourceLoadingRequest
  ) {
    guard let id = requests.first(where: { $0.value === request })?.key else { return }
    requests[id] = nil
    offsets[id] = nil
    session.getAllTasks { tasks in tasks.first { $0.taskIdentifier == id }?.cancel() }
  }

  private func finish(_ task: URLSessionTask, error: Error? = nil) {
    let id = task.taskIdentifier
    offsets[id] = nil
    guard let request = requests.removeValue(forKey: id), !request.isCancelled else { return }
    if let error {
      failure = error.localizedDescription
      request.finishLoading(with: error)
    } else {
      request.finishLoading()
    }
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    let id = dataTask.taskIdentifier
    guard let request = requests[id], let http = response as? HTTPURLResponse else {
      completionHandler(.cancel)
      return
    }
    guard http.statusCode == 200 || http.statusCode == 206 else {
      finish(dataTask, error: Problem("音频服务器返回 HTTP \(http.statusCode)。"))
      completionHandler(.cancel)
      return
    }
    var length = response.expectedContentLength
    var offset: Int64 = 0
    if http.statusCode == 206 {
      let range = http.value(forHTTPHeaderField: "Content-Range") ?? ""
      let fields = range.split { " -/".contains($0) }
      guard fields.count == 4, fields[0].lowercased() == "bytes",
        let start = Int64(fields[1]), start >= 0, let end = Int64(fields[2]), end >= start,
        let total = Int64(fields[3]), total > end
      else {
        finish(dataTask, error: Problem("音频服务器返回的分段信息无效。"))
        completionHandler(.cancel)
        return
      }
      length = total
      offset = start
    }
    offsets[id] = offset
    if let info = request.contentInformationRequest {
      let type = response.mimeType.flatMap { UTType(mimeType: $0) }
      let fallback = UTType(filenameExtension: response.url?.pathExtension ?? "")
      let audio =
        [type, fallback].compactMap { $0 }.first { $0.conforms(to: .audiovisualContent) } ?? .mp3
      if let allowed = info.allowedContentTypes, !allowed.isEmpty,
        !allowed.contains(audio.identifier)
      {
        finish(dataTask, error: Problem("此音频格式不受支持。"))
        completionHandler(.cancel)
        return
      }
      info.contentType = audio.identifier
      if length >= 0 { info.contentLength = length }
      info.isByteRangeAccessSupported =
        http.statusCode == 206
        || http.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased() == "bytes"
    }
    if request.dataRequest == nil {
      finish(dataTask)
      completionHandler(.cancel)
    } else {
      completionHandler(.allow)
    }
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    let id = dataTask.taskIdentifier
    guard let req = requests[id]?.dataRequest, let start = offsets[id] else { return }
    let position = max(req.currentOffset, req.requestedOffset)
    offsets[id] = start + Int64(data.count)
    guard start <= position else {
      finish(dataTask, error: Problem("音频分段不连续。"))
      dataTask.cancel()
      return
    }
    let skip = Int(position - start)
    guard skip < data.count else { return }
    let remaining =
      req.requestsAllDataToEndOfResource
      ? Int.max : req.requestedLength - Int(position - req.requestedOffset)
    if remaining > 0 { req.respond(with: data.dropFirst(skip).prefix(remaining)) }
    if remaining <= data.count - skip {
      finish(dataTask)
      dataTask.cancel()
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    finish(task, error: error)
  }
}
