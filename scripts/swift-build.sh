#!/bin/bash
# Keep the SDK used for linking distinct from the minimum supported OS.
set -euo pipefail
cd "$(dirname "$0")/.."
sdk="$(xcrun --sdk macosx --show-sdk-path)"
version="$(xcrun --sdk macosx --show-sdk-version)"
minimum="$(plutil -extract LSMinimumSystemVersion raw Info.plist)"
swift build --sdk "$sdk" -Xlinker -platform_version -Xlinker macos \
  -Xlinker "$minimum" -Xlinker "$version" "$@"
