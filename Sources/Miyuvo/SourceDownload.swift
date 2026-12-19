import CryptoKit
import Foundation
import JavaScriptCore

struct SourceDownload {
  static let limit = 4 * 1024 * 1024
  let host: String
  let scripts: [Script]

  static func rememberByDefault(_ link: String) -> Bool {
    guard let parts = URLComponents(string: link) else { return false }
    return parts.query == nil && parts.fragment == nil
  }

  func selected(for target: Script?) throws -> Self {
    guard let target else { return self }
    guard let item = scripts.first(where: { $0.id == target.id }) else {
      throw Problem("链接中找不到原音源。请核对原链接或通过「从链接导入」另行添加。")
    }
    return Self(host: host, scripts: [item])
  }

  func entries(remembering link: String?) -> [Script] {
    scripts.map { source in
      var source = source
      source.origin = .online(host: host, link: link)
      return source
    }
  }

  static func allowed(_ url: URL) -> Bool {
    url.scheme?.lowercased() == "https" && url.host?.isEmpty == false
      && url.user == nil && url.password == nil
  }

  static func link(_ text: String) throws -> URL {
    let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !input.contains(where: \.isWhitespace),
      var parts = URLComponents(string: input), let url = parts.url, allowed(url)
    else { throw Problem("请粘贴完整的 HTTPS 链接，链接中不能包含用户名或密码。") }
    parts.fragment = nil
    let path = parts.percentEncodedPath.split(separator: "/")
    if parts.host?.lowercased() == "github.com", parts.port == nil, path.count >= 5,
      path[2] == "blob"
    {
      parts.host = "raw.githubusercontent.com"
      parts.percentEncodedPath = "/" + (path.prefix(2) + path.dropFirst(3)).joined(separator: "/")
    }
    guard let result = parts.url else { throw Problem("无法识别这个链接。") }
    return result
  }

  private final class Redirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping (URLRequest?) -> Void
    ) {
      completionHandler(request.url.map(SourceDownload.allowed) == true ? request : nil)
    }
  }

  static func fetch(_ text: String, configuration: URLSessionConfiguration) async throws -> Self {
    let url = try link(text)
    configuration.timeoutIntervalForRequest = 15
    configuration.timeoutIntervalForResource = 30
    configuration.httpShouldSetCookies = false
    configuration.urlCredentialStorage = nil
    configuration.urlCache = nil
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }
    let (stream, response) = try await session.bytes(
      for: URLRequest(url: url), delegate: Redirects())
    guard let http = response as? HTTPURLResponse, let final = response.url, allowed(final)
    else { throw Problem("音源链接跳转到了不受支持的地址。") }
    guard (200..<300).contains(http.statusCode) else {
      throw Problem("下载失败（HTTP \(http.statusCode)），请检查链接和访问权限。")
    }
    guard response.mimeType != "text/html" else { throw Problem("链接返回了网页，请复制脚本原文链接。") }
    guard response.expectedContentLength <= limit else { throw tooLarge }
    var data = Data()
    for try await byte in stream {
      guard data.count < limit else { throw tooLarge }
      if data.count.isMultiple(of: 16384) { try Task.checkCancellation() }
      data.append(byte)
    }
    try Task.checkCancellation()
    return Self(host: final.host ?? "", scripts: try parse(data, from: url))
  }

  private static var tooLarge: Problem { Problem("下载或解压后的音源总大小不能超过 4 MB。") }

  static func parse(_ data: Data, from url: URL) throws -> [Script] {
    guard data.count <= limit else { throw tooLarge }
    guard var text = String(data: data, encoding: .utf8) else {
      throw Problem("音源文件需要使用 UTF-8 编码。")
    }
    if text.first == "\u{feff}" { text.removeFirst() }
    let first = text.first { !$0.isWhitespace }
    guard let first, first != "<" else { throw Problem("内容为空或是网页，请复制脚本原文链接。") }
    let entries: [Script]
    if first == "{", let list = try? LX.sourceList(data) {
      entries = list
    } else {
      entries = [Script(id: "", name: url.host ?? "在线音源", script: text)]
    }
    guard (1...64).contains(entries.count), Set(entries.map(\.id)).count == entries.count else {
      throw Problem("每次可导入 1 到 64 个音源，标识不能重复。")
    }
    var remaining = limit
    return try entries.map { entry in
      try Task.checkCancellation()
      let code = try entry.decoded()
      remaining -= code.utf8.count
      guard remaining >= 0 else { throw tooLarge }
      guard !code.utf8.contains(0), code.contains("lx") || code.contains("@name"),
        let context = JSGlobalContextCreate(nil), let source = JSStringCreateWithUTF8CString(code)
      else { throw Problem("未识别到 LX 音源，请检查脚本或 user_api.json 文件。") }
      // Check syntax without evaluating the untrusted program.
      let valid = JSCheckScriptSyntax(context, source, nil, 1, nil)
      JSStringRelease(source)
      JSGlobalContextRelease(context)
      guard valid else { throw Problem("JavaScript 语法有误，请检查音源文件。") }
      let name =
        entry.scriptInfo(code)["name"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      guard !name.isEmpty, name.count <= 120, !name.contains(where: \.isNewline) else {
        throw Problem("音源名称为空或过长。")
      }
      // A remote list cannot choose the ID of an existing local source.
      let digest = SHA256.hash(data: Data((url.absoluteString + "\n" + entry.id).utf8))
      return Script(id: "link-" + Data(digest).base64EncodedString(), name: name, script: code)
    }
  }
}
