#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/swift-build.sh -c release
bin="$(./scripts/swift-build.sh -c release --show-bin-path)"
sdk="$(xcrun --sdk macosx --show-sdk-version)"
for binary in Miyuvo MiyuvoSource; do
  linked="$(xcrun vtool -show-build "$bin/$binary" | awk '$1 == "sdk" { print $2 }')"
  if [[ "$linked" != "$sdk" && "$linked.0" != "$sdk" ]]; then
    echo "$binary linked against SDK $linked, expected $sdk" >&2
    exit 1
  fi
done
app="$PWD/dist/Miyuvo.app"
icons="$PWD/.build/Miyuvo.iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
cp "$bin/Miyuvo" "$app/Contents/MacOS/"
strip -x "$app/Contents/MacOS/Miyuvo"
cp Resources/*.jpg Resources/release.pub LICENSE "$app/Contents/Resources/"
cp Info.plist "$app/Contents/Info.plist"
render_icon() {
  local size="$1" target="$2"
  if [[ -f "Resources/Icon-$size.png" ]]; then
    cp "Resources/Icon-$size.png" "$target"
  else
    sips -z "$size" "$size" Resources/Icon.png --out "$target" >/dev/null
  fi
}
for n in 16 32 128 256 512; do
  render_icon "$n" "$icons/icon_${n}x${n}.png"
  render_icon "$((n*2))" "$icons/icon_${n}x${n}@2x.png"
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/Miyuvo.icns"
helper="$app/Contents/Helpers/MiyuvoSource.app"
mkdir -p "$helper/Contents/MacOS"
cp "$bin/MiyuvoSource" "$helper/Contents/MacOS/"
strip -x "$helper/Contents/MacOS/MiyuvoSource"
cp scripts/Source.plist "$helper/Contents/Info.plist"
codesign --force --sign - "$helper"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
du -sh "$app"
