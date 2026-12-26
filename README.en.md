[![Miyuvo · Music for Mac](https://doithoo.github.io/Miyuvo/assets/miyuvo.jpg)](https://doithoo.github.io/Miyuvo/en.html)

<h1 align="center">Miyuvo</h1>

<p align="center">A free, open-source music player for Mac.<br>Save a moment in a song. Replay it from the exact second you loved.</p>

<p align="center">
  <strong><a href="https://github.com/Doithoo/Miyuvo/releases/download/v4.7.2/Miyuvo-4.7.2-arm64.dmg">Download ↓</a></strong> ·
  <a href="https://doithoo.github.io/Miyuvo/en.html">Live demo ↗</a> ·
  <a href="https://doithoo.github.io/Miyuvo/guide-en.html">User guide</a> ·
  <a href="README.md">简体中文</a>
</p>

<p align="center"><sub>4.7.2　·　Apple silicon　·　macOS 14+　·　4.3 MiB</sub></p>

## Start with a song

Drag a folder into the window, double-click a track and click the cover in the player bar. Watch the record spin as the lyrics scroll. Press <kbd>⌘</kbd> <kbd>B</kbd> to save a moment. Find it again in your listening history.

<a href="https://doithoo.github.io/Miyuvo/en.html#features">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://doithoo.github.io/Miyuvo/assets/player-dark.jpg">
    <img alt="Miyuvo for Mac showing a vinyl record and synced lyrics side by side" src="https://doithoo.github.io/Miyuvo/assets/player-light.jpg" width="100%">
  </picture>
</a>

**[Synced lyrics](https://doithoo.github.io/Miyuvo/en.html#features)**<br>
Jump to a line, adjust timing, show translations and export LRC or plain text.

**[Smart playlists](https://doithoo.github.io/Miyuvo/en.html#library)**<br>
Filter by artist, duration or download status. Find tracks by lyrics or pinyin and browse your listening calendar.

**[Music visualizers](https://doithoo.github.io/Miyuvo/en.html#visual)**<br>
Choose from four visual styles, or close the window and control playback from the menu bar.

**[Sound](https://doithoo.github.io/Miyuvo/en.html#sound)**<br>
Apply a five-band EQ to supported local and downloaded files. Choose gapless playback, crossfade or a specific output device.

**[Offline listening](https://doithoo.github.io/Miyuvo/en.html#everyday)**<br>
Play your own files or save authorized downloads for later.

## Installation

1. Check **Apple menu → About This Mac**. The 4.7.2 download requires Apple silicon and macOS 14 or later. **The app interface is in Simplified Chinese.** The website is available in English and Chinese.
2. Get the DMG from [GitHub Releases](https://github.com/Doithoo/Miyuvo/releases/tag/v4.7.2). The build is ad hoc signed and **has not been notarized by Apple**. macOS may prevent it from opening. Verify the source and checksum before installing.
3. Quit any running copy, open the disk image and drag Miyuvo into Applications. Check for updates under Settings → Updates (设置 → 更新). No GitHub login is required.

<details>
<summary>Verify the SHA-256 checksum for 4.7.2</summary>

Run this command and compare its output with the [published checksums](https://github.com/Doithoo/Miyuvo/releases/download/v4.7.2/SHA256SUMS). If the values differ, do not install the file.

```sh
shasum -a 256 ~/Downloads/Miyuvo-4.7.2-arm64.dmg
```

`36ead3fd6bbd6e571b0ca84d9affa25198a3266f01ba76927ab73eeba24cc4c5`

</details>

## Music sources and privacy

No account or LX Music installation is required. Start with local files, public Audius tracks or SomaFM radio. Importing an LX playlist transfers track information only. Some catalogs provide search results without playback rights. Only enable sources you trust and are authorized to use.

Your library and listening history stay on your Mac by default. Online services and enabled scripts may receive search terms or track details. Remove private paths, credentials, playlists and scripts before [reporting an issue](https://github.com/Doithoo/Miyuvo/issues/new/choose).

## Listening notes and feedback

[Read listening notes](https://github.com/Doithoo/Miyuvo/issues?q=is%3Aissue%20label%3Alistening-note) · [Write a review](https://github.com/Doithoo/Miyuvo/issues/new?template=review.md) · [Report a bug](https://github.com/Doithoo/Miyuvo/issues/new?template=bug.md) · [Suggest a feature](https://github.com/Doithoo/Miyuvo/issues/new?template=idea.md)

GitHub posts are public. Only reviews with the author's permission will be quoted on the [website](https://doithoo.github.io/Miyuvo/en.html#feedback).

## Build from source

Miyuvo uses SwiftUI, AppKit and AVFoundation with no third-party Swift packages. With Xcode 26 or later, run these commands in the repository root.

```sh
swift test
./scripts/build.sh
open dist/Miyuvo.app
```

[Keyboard shortcuts](https://doithoo.github.io/Miyuvo/guide-en.html#shortcuts) · [Developer notes (Chinese)](docs/Guide.md#开发与验证) · [Website source](https://github.com/Doithoo/Miyuvo/tree/main/website) · [MIT license](LICENSE)

Third-party music, artwork, lyrics and scripts belong to their respective rights holders.
