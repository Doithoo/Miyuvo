#!/bin/bash
# Build a drag-to-install disk image and verify the mounted copy before shipping.
set -euo pipefail
cd "$(dirname "$0")/.."
image="$1"
work="$(mktemp -d "$PWD/.build/dmg.XXXXXX")"
mount="$work/volume"
cleanup() {
  if [[ -d "$mount" ]]; then
    hdiutil detach "$mount" -quiet || return 1
  fi
  rm -rf "$work"
}
trap cleanup EXIT
mkdir "$work/root"
ditto dist/Miyuvo.app "$work/root/Miyuvo.app"
ln -s /Applications "$work/root/Applications"
hdiutil create -quiet -volname Miyuvo -fs HFS+ -format UDZO -srcfolder "$work/root" "$image"
hdiutil verify -quiet "$image"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mount" "$image"
[[ "$(readlink "$mount/Applications")" == "/Applications" ]]
codesign --verify --deep --strict "$mount/Miyuvo.app"
diff -qr dist/Miyuvo.app "$mount/Miyuvo.app"
hdiutil detach -quiet "$mount"
