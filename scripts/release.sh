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
# GitHub provides both source archives for the tag. Only publish the installer,
# the application updater's two files and their checksums.
swift scripts/sign-release.swift "$arch" "$version" "$build" "$stage"
artifacts=("Miyuvo-$version-$arch.dmg" "Miyuvo-$version-$arch.zip" "Update-$arch.json")
(cd "$stage" && shasum -a 256 "${artifacts[@]}" > SHA256SUMS)
# Keep an old manual archive out of wildcard uploads when rebuilding a version.
legacy="$out/Miyuvo-$version-source.zip"
if [[ -f "$legacy" ]]; then
  backup="$(mktemp -d "$PWD/.build/legacy-source.XXXXXX")"
  mv "$legacy" "$backup/"
  echo "Previous manual source archive saved in $backup"
fi
for file in "${artifacts[@]}" SHA256SUMS; do
  cp "$stage/$file" "$out/"
done
(cd "$out" && shasum -a 256 -c SHA256SUMS)
