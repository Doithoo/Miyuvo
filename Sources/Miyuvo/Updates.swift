import CryptoKit
import SwiftUI

struct ReleaseInfo: Codable {
  let architecture: String
  let version: String
  let build: Int
  let hash: String
  let signature: String
  #if arch(arm64)
    static let arch = "arm64"
  #else
    static let arch = "x86_64"
  #endif
  var filename: String { "Miyuvo-\(version)-\(architecture).zip" }
  func verify(_ key: Data) throws {
    let fields = version.components(separatedBy: ".")
    guard architecture == Self.arch, build > 0, fields.count == 3,
      fields.allSatisfy({
        !$0.isEmpty && $0.count <= 8 && $0.utf8.allSatisfy { (48...57).contains($0) }
      }),
      let sig = Data(base64Encoded: signature),
      try Curve25519.Signing.PublicKey(rawRepresentation: key).isValidSignature(
        sig, for: Data("\(architecture)\n\(version)\n\(build)\n\(hash)".utf8))
    else {
      throw Problem("更新签名无效，已停止。")
    }
  }
  func checkArchive(_ bytes: Data) throws {
    guard Data(SHA256.hash(data: bytes)).base64EncodedString() == hash else {
      throw Problem("安装包校验失败，请重新检查更新。")
    }
  }
}

struct PendingRelease {
  let info: ReleaseInfo
  let bytes: Data
}

enum Distribution {
  static let repo = "Doithoo/Miyuvo"
  static let fm = FileManager.default
  static func command(_ path: String, _ args: [String], failure: String) throws {
    let job = Process()
    job.executableURL = URL(fileURLWithPath: path)
    job.arguments = args
    job.standardInput = FileHandle.nullDevice
    job.standardOutput = FileHandle.nullDevice
    job.standardError = FileHandle.nullDevice
    try job.run()
    let timer = DispatchWorkItem { if job.isRunning { job.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 90, execute: timer)
    defer { timer.cancel() }
    job.waitUntilExit()
    guard job.terminationStatus == 0 else { throw Problem(failure) }
  }
  static var manifestURL: URL {
    URL(string: "https://github.com/\(repo)/releases/latest/download/Update-\(ReleaseInfo.arch).json")!
  }

  // A new release can become "latest" between the manifest and archive requests.
  static func archiveURL(for info: ReleaseInfo) -> URL {
    URL(string: "https://github.com/\(repo)/releases/download/v\(info.version)/\(info.filename)")!
  }

  private static func download(_ address: URL, limit: Int, session: URLSession) async throws -> Data {
    let (file, response) = try await session.download(from: address)
    defer { try? fm.removeItem(at: file) }
    switch (response as? HTTPURLResponse)?.statusCode {
    case 200: break
    case 404: throw Problem("暂时找不到适用于这台 Mac 的更新文件，请稍后再试。")
    default: throw Problem("无法从 GitHub 获取更新，请检查网络连接后重试。")
    }
    guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
      size > 0, size <= limit
    else { throw Problem("更新文件大小异常。") }
    return try Data(contentsOf: file)
  }

  static func check(build: Int, key: Data) async throws -> PendingRelease? {
    let session = URLSession(configuration: .ephemeral)
    defer { session.finishTasksAndInvalidate() }
    let json = try await download(manifestURL, limit: 4096, session: session)
    guard let info = try? JSONDecoder().decode(ReleaseInfo.self, from: json) else {
      throw Problem("无法读取更新信息，请稍后再试。")
    }
    try info.verify(key)
    guard info.build > build else { return nil }
    do {
      let bytes = try await download(archiveURL(for: info), limit: 64 * 1024 * 1024, session: session)
      try info.checkArchive(bytes)
      await MainActor.run { UsageCounts.shared.use(.update, success: true) }
      return PendingRelease(info: info, bytes: bytes)
    } catch {
      if !Task.isCancelled { await MainActor.run { UsageCounts.shared.use(.update, success: false) } }
      throw error
    }
  }

  static func swap(_ pending: PendingRelease, at app: URL, key: Data, build: Int, launch: Bool)
    throws
  {
    try pending.info.verify(key)
    try pending.info.checkArchive(pending.bytes)
    guard pending.info.build > build, app.lastPathComponent == "Miyuvo.app",
      app.resolvingSymlinksInPath().path == app.standardizedFileURL.path
    else { throw Problem("无法在当前位置安装更新。") }
    let folder = app.deletingLastPathComponent().appending(
      path: ".miyuvo-update-" + UUID().uuidString)
    try fm.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    var keep = false
    defer { if !keep { try? fm.removeItem(at: folder) } }
    let archive = folder.appending(path: "update.zip")
    try pending.bytes.write(to: archive)
    try command("/usr/bin/ditto", ["-x", "-k", archive.path, folder.path], failure: "无法解压安装包。")
    let new = folder.appending(path: "Miyuvo.app")
    let properties = try Data(contentsOf: new.appending(path: "Contents/Info.plist"))
    guard
      let fields = try PropertyListSerialization.propertyList(from: properties, format: nil)
        as? [String: Any],
      fields["CFBundleIdentifier"] as? String == "org.miyuvo-player.mac",
      fields["CFBundleVersion"] as? String == String(pending.info.build),
      fields["CFBundleShortVersionString"] as? String == pending.info.version,
      try Data(contentsOf: new.appending(path: "Contents/Resources/release.pub"))
        == key.base64EncodedData()
    else { throw Problem("安装包版本或身份不匹配。") }
    try command(
      "/usr/bin/codesign", ["--verify", "--strict", "--deep", new.path], failure: "应用签名校验未通过。")
    guard renamex_np(app.path, new.path, UInt32(RENAME_SWAP)) == 0 else {
      throw Problem("无法替换应用，请确认所在目录可写。")
    }
    if launch {
      do { try command("/usr/bin/open", ["-n", app.path], failure: "无法启动新版本。") } catch {
        if renamex_np(app.path, new.path, UInt32(RENAME_SWAP)) != 0 { keep = true }
        throw error
      }
    }
  }
}

@MainActor @Observable final class Updates {
  var busy = false
  var message = ""
  var pending: PendingRelease?
  @ObservationIgnored private let defaults: UserDefaults
  var automatic: Bool {
    didSet {
      defaults.set(automatic, forKey: "automaticUpdates")
      schedule()
    }
  }
  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    automatic = defaults.bool(forKey: "automaticUpdates")
    defaults.removeObject(forKey: "privateReleases")
  }
  @ObservationIgnored private var timer: Task<Void, Never>?
  private var build: Int {
    Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
  }
  private var key: Data? {
    guard let url = Bundle.main.url(forResource: "release", withExtension: "pub"),
      let bytes = try? Data(contentsOf: url)
    else { return nil }
    return Data(base64Encoded: bytes)
  }
  func schedule() {
    timer?.cancel()
    guard automatic else { return }
    timer = Task { [weak self, defaults] in
      while !Task.isCancelled {
        let elapsed =
          Date().timeIntervalSince1970 - defaults.double(forKey: "lastUpdateCheck")
        if elapsed >= 86400 && self?.pending == nil { self?.check() }
        try? await Task.sleep(for: .seconds(3600))
      }
    }
  }
  func check() {
    guard !busy else { return }
    guard let key, build > 0 else {
      message = "请从安装好的 Miyuvo.app 检查更新。"
      return
    }
    busy = true
    pending = nil
    message = "正在检查更新…"
    defaults.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheck")
    Task {
      defer { busy = false }
      do {
        pending = try await Distribution.check(build: build, key: key)
        message = pending.map { "已校验 \($0.info.version)，可安装。" } ?? "当前已是最新版本。"
      } catch { message = error.localizedDescription }
    }
  }
  func install(_ player: Player) {
    guard let pending, let key, !busy else { return }
    busy = true
    message = "正在安装…"
    player.prepareForUpgrade()
    do {
      try Distribution.swap(
        pending, at: Bundle.main.bundleURL, key: key, build: build, launch: true)
      NSApp.terminate(nil)
    } catch {
      message = error.localizedDescription
      busy = false
    }
  }
}

struct UpdatePane: View {
  @Environment(Updates.self) private var updates
  @Environment(Player.self) private var player
  @State private var confirm = false
  var body: some View {
    @Bindable var updates = updates
    return Form {
      Section(
        "Miyuvo · "
          + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
      ) {
        Toggle("每天自动检查并下载更新", isOn: $updates.automatic).setting(.automatic)
        Text("从 GitHub 下载更新并校验签名。由你确认安装，重启前会保存播放进度。")
          .foregroundStyle(.secondary)
      }
      Section {
        HStack {
          Button("检查更新") { updates.check() }.setting(.check)
          if updates.busy { ProgressView().controlSize(.small) }
          Spacer()
          if let url = URL(string: "https://github.com/\(Distribution.repo)/releases/latest") {
            Link("查看发行说明", destination: url)
          }
          if updates.pending != nil {
            Button("安装并重新打开…") { confirm = true }.buttonStyle(.borderedProminent)
          }
        }.disabled(updates.busy)
        if !updates.message.isEmpty { Text(updates.message).textSelection(.enabled) }
      }
    }.alert("保存播放进度并重新打开 Miyuvo？", isPresented: $confirm) {
      Button("取消", role: .cancel) {}
      Button("安装") { updates.install(player) }
    }
  }
}

struct UpdateMenuItem: View {
  let available: Bool
  @Environment(\.openSettings) var openSettings
  @AppStorage("settingsTab") var tab = SettingsTab.general
  var body: some View {
    Button(available ? "安装新版本…" : "软件更新…") {
      tab = .updates
      openSettings()
    }
  }
}
