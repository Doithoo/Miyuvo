// swift-tools-version: 5.10
import PackageDescription

let package = Package(
  name: "Miyuvo",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "Miyuvo", targets: ["Miyuvo"]),
    .executable(name: "MiyuvoSource", targets: ["MiyuvoSource"]),
  ],
  targets: [
    .target(name: "MiyuvoNetwork"),
    .executableTarget(name: "Miyuvo", dependencies: ["MiyuvoNetwork"]),
    .executableTarget(name: "MiyuvoSource", dependencies: ["MiyuvoNetwork"]),
    .testTarget(name: "MiyuvoTests", dependencies: ["Miyuvo", "MiyuvoNetwork"]),
  ]
)
