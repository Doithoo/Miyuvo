#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/swift-build.sh -c release -Xswiftc -Osize -Xlinker -dead_strip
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
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Miyuvo" "$app/Contents/MacOS/"
strip -x "$app/Contents/MacOS/Miyuvo"
cp Resources/*.jpg Resources/release.pub CHANGELOG.md LICENSE "$app/Contents/Resources/"
cp RIGHTS.md "$app/Contents/Resources/COPYRIGHT.md"
cp TRADEMARKS.md THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
mkdir -p "$app/Contents/Resources/legal"
cp legal/CC-BY-SA-4.0.txt "$app/Contents/Resources/legal/"
cp Info.plist "$app/Contents/Info.plist"
# Compile both the layered icon and the legacy macOS fallback from the same SVG.
icons="$(mktemp -d "$PWD/.build/icons.XXXXXX")"
trap 'rm -rf "$icons"' EXIT
icon="$(plutil -extract CFBundleIconName raw Info.plist)"
minimum="$(plutil -extract LSMinimumSystemVersion raw Info.plist)"
xcrun actool "$PWD/Resources/$icon.icon" --compile "$icons" --optimization space --app-icon "$icon" \
  --output-partial-info-plist "$icons/Info.plist" --platform macosx --target-device mac \
  --minimum-deployment-target "$minimum" --output-format human-readable-text \
  --errors --warnings --notices
for key in CFBundleIconName CFBundleIconFile; do
  [[ "$(plutil -extract "$key" raw "$icons/Info.plist")" == "$(plutil -extract "$key" raw Info.plist)" ]]
done
cp "$icons/Assets.car" "$icons/$icon.icns" "$app/Contents/Resources/"
cp "Resources/$icon.icon/Assets/Solo.svg" "$app/Contents/Resources/"
helper="$app/Contents/Helpers/MiyuvoSource.app"
mkdir -p "$helper/Contents/MacOS"
cp "$bin/MiyuvoSource" "$helper/Contents/MacOS/"
strip -x "$helper/Contents/MacOS/MiyuvoSource"
cp scripts/Source.plist "$helper/Contents/Info.plist"
codesign --force --sign - "$helper"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
# Packaging preserves the bundle timestamp. Refresh it when rebuilding in place
# so Launch Services notices changed icons when an older copy is replaced.
touch "$app"
du -sh "$app"
