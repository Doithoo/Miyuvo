// swift-tools-version: 5.10
// Copyright (c) 2026 Miyuvo contributors
// SPDX-License-Identifier: AGPL-3.0-only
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
