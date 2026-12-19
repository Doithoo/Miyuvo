// Run from the repository root. The signing key is independent of Apple code signing.
import CryptoKit
import Foundation

enum Failure: Error { case arguments, wrongKey }
let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser.appending(
  path: "Library/Application Support/MiyuvoRelease")
let keyFile = home.appending(path: "signing.key")
let args = CommandLine.arguments
let publicFile = URL(fileURLWithPath: "Resources/release.pub")
if args.count == 2, args[1] == "--initialize" {
  guard !fm.fileExists(atPath: publicFile.path), !fm.fileExists(atPath: keyFile.path) else {
    throw Failure.wrongKey
  }
  try fm.createDirectory(
    at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  umask(0o077)
  let key = Curve25519.Signing.PrivateKey()
  try key.rawRepresentation.write(to: keyFile, options: .withoutOverwriting)
  try key.publicKey.rawRepresentation.base64EncodedData().write(
    to: publicFile, options: .withoutOverwriting)
} else {
  guard args.count == 5, ["arm64", "x86_64"].contains(args[1]), let build = Int(args[3]), build > 0
  else { throw Failure.arguments }
  let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: keyFile))
  guard key.publicKey.rawRepresentation.base64EncodedData() == (try Data(contentsOf: publicFile))
  else { throw Failure.wrongKey }
  let folder = URL(fileURLWithPath: args[4])
  let path = "Miyuvo-\(args[2])-\(args[1]).zip"
  let bytes = try Data(contentsOf: folder.appending(path: path))
  let hash = Data(SHA256.hash(data: bytes)).base64EncodedString()
  let payload = Data("\(args[1])\n\(args[2])\n\(build)\n\(hash)".utf8)
  let signature = try key.signature(for: payload).base64EncodedString()
  let fields: [String: Any] = [
    "architecture": args[1], "version": args[2], "build": build, "hash": hash,
    "signature": signature,
  ]
  try JSONSerialization.data(withJSONObject: fields, options: .sortedKeys).write(
    to: folder.appending(path: "Update-\(args[1]).json"), options: .atomic)
}
