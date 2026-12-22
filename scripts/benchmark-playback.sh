#!/bin/bash
# Use an isolated preview, with a separate bundle identifier and build directory.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$PWD/.build/playback-benchmark"
options=(--scratch-path "$scratch" -c release -Xswiftc -DDEBUG -Xswiftc -Osize -Xlinker -dead_strip)
./scripts/swift-build.sh "${options[@]}" --product Miyuvo
bin="$(./scripts/swift-build.sh "${options[@]}" --show-bin-path)"
stage="$(mktemp -d "$scratch/Preview.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Benchmark.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp "$bin/Miyuvo" "$app/MacOS/"
cp Info.plist "$app/"
cp Resources/*.jpg "$app/Resources/"
plutil -replace CFBundleIdentifier -string org.miyuvo-player.benchmark "$app/Info.plist"
codesign --force --sign - "$stage/Benchmark.app"
# The last sample hides the window. Do not restore that state on the next run.
MIYUVO_MEASURE_START=0 MIYUVO_MEASURE_PLAYBACK=1 MIYUVO_SNAPSHOT="$stage/preview" \
  MIYUVO_ACTIVE_PREVIEW=1 MIYUVO_PAGE=local MIYUVO_THEME=light MIYUVO_WIDTH=1368 \
  "$app/MacOS/Miyuvo" -ApplePersistenceIgnoreState YES -mainCloseAction background -rememberScroll YES
