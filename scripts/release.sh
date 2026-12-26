#!/bin/bash
# Prepare local distribution artifacts. Publishing is a separate decision.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
build="$(plutil -extract CFBundleVersion raw Info.plist)"
arch="$(uname -m)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[0-9]+$ ]]
[[ "$version" == "$(plutil -extract CFBundleShortVersionString raw scripts/Source.plist)" ]]
[[ "$build" == "$(plutil -extract CFBundleVersion raw scripts/Source.plist)" ]]
./scripts/build.sh
./scripts/check-source.sh
out="dist/$version"
mkdir -p "$out"
stage="$(mktemp -d "$PWD/.build/package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
./scripts/dmg.sh "$stage/Miyuvo-$version-$arch.dmg"
# Avoid copying local UID/GID and extended metadata into distribution ZIPs.
(cd dist && zip -Xqry "$stage/Miyuvo-$version-$arch.zip" Miyuvo.app)
zip -Xq "$stage/Miyuvo-$version-source.zip" .gitignore Info.plist Package.swift LICENSE README.md README.en.md CHANGELOG.md docs/Guide.md docs/images/*.jpg \
  Resources/Miyuvo.icon/icon.json Resources/Miyuvo.icon/Assets/*.svg \
  Resources/*.jpg Resources/*.png Resources/release.pub Sources/*/*.swift Tests/*/*.swift \
  scripts/*.sh scripts/*.swift scripts/*.py scripts/Source.plist
swift scripts/sign-release.swift "$arch" "$version" "$build" "$stage"
(cd "$stage" && shasum -a 256 *.dmg *.zip *.json > SHA256SUMS)
cp "$stage"/* "$out/"
(cd "$out" && shasum -a 256 -c SHA256SUMS)
