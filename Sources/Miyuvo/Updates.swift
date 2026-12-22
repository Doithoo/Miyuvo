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
    job.environment = ProcessInfo.processInfo.environment.merging([
      "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1",
    ]) { _, new in new }
    try job.run()
    let timer = DispatchWorkItem { if job.isRunning { job.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 90, execute: timer)
    defer { timer.cancel() }
    job.waitUntilExit()
    guard job.terminationStatus == 0 else { throw Problem(failure) }
  }
  static func download(_ name: String, folder: URL, privateAccess: Bool) async throws -> Data {
    let target = folder.appending(path: name)
    let file: URL
    if privateAccess {
      guard
        let gh = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first(
          where: fm.isExecutableFile(atPath:))
      else { throw Problem("私有版本需要已登录的 GitHub CLI。") }
      try command(
        gh, ["release", "download", "-R", "github.com/" + repo, "-p", name, "-O", target.path],
        failure: "无法下载，请检查网络、GitHub CLI 登录状态及仓库访问权限。")
      file = target
    } else {
      guard
        let address = URL(
          string: "https://github.com/" + repo + "/releases/latest/download/" + name)
      else { throw Problem("无效地址") }
      let (url, response) = try await URLSession.shared.download(from: address)
      guard (response as? HTTPURLResponse)?.statusCode == 200 else {
        throw Problem("未找到公开版本。私有测试请在设置中使用 GitHub CLI。")
      }
      file = url
    }
    defer { try? fm.removeItem(at: file) }
    guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
      size <= (name.hasSuffix(".zip") ? 64 * 1024 * 1024 : 4096)
    else { throw Problem("更新文件大小异常。") }
    return try Data(contentsOf: file)
  }
  static func check(build: Int, key: Data, privateAccess: Bool) async throws -> PendingRelease? {
    let directory = fm.temporaryDirectory.appending(path: UUID().uuidString)
    try fm.createDirectory(
      at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: directory) }
    let json = try await download(
      "Update-\(ReleaseInfo.arch).json", folder: directory, privateAccess: privateAccess)
    let info = try JSONDecoder().decode(ReleaseInfo.self, from: json)
    try info.verify(key)
    guard info.build > build else { return nil }
    let bytes = try await download(info.filename, folder: directory, privateAccess: privateAccess)
    try info.checkArchive(bytes)
    return PendingRelease(info: info, bytes: bytes)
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
  var automatic = UserDefaults.standard.bool(forKey: "automaticUpdates") {
    didSet {
      UserDefaults.standard.set(automatic, forKey: "automaticUpdates")
      schedule()
    }
  }
  var privateAccess = UserDefaults.standard.object(forKey: "privateReleases") as? Bool ?? true {
    didSet { UserDefaults.standard.set(privateAccess, forKey: "privateReleases") }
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
    timer = Task { [weak self] in
      while !Task.isCancelled {
        let elapsed =
          Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: "lastUpdateCheck")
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
    message = "正在检查更新…"
    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheck")
    Task {
      defer { busy = false }
      do {
        pending = try await Distribution.check(build: build, key: key, privateAccess: privateAccess)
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
        Toggle("使用 GitHub CLI 访问私有版本", isOn: $updates.privateAccess).setting(.github)
        Text("从 Doithoo/Miyuvo 获取发行包。私有版本通过本机已登录的 gh 下载。通过签名校验后，由你确认安装和重启。").foregroundStyle(
          .secondary)
      }
      Section {
        HStack {
          Button("检查更新") { updates.check() }.setting(.check)
          if updates.busy { ProgressView().controlSize(.small) }
          Spacer()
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
