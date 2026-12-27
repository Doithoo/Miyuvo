[![Miyuvo · Music for Mac](https://doithoo.github.io/Miyuvo/assets/miyuvo.jpg)](https://doithoo.github.io/Miyuvo/en.html)

<h1 align="center">Miyuvo</h1>

<p align="center">A free, open-source music player for Mac.<br>Save a moment in a song. Replay it from the exact second you loved.</p>

<p align="center">
  <strong><a href="https://github.com/Doithoo/Miyuvo/releases/download/v4.7.5/Miyuvo-4.7.5-arm64.dmg">Download ↓</a></strong> ·
  <a href="https://doithoo.github.io/Miyuvo/en.html">Live demo ↗</a> ·
  <a href="https://doithoo.github.io/Miyuvo/guide-en.html">User guide</a> ·
  <a href="#privacy-and-data-collection">Privacy</a> ·
  <a href="README.md">简体中文</a>
</p>

<p align="center"><sub>4.7.5　·　Apple silicon　·　macOS 14+　·　4.3 MiB</sub></p>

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

## Privacy and data collection

Your library, playlists and listening history stay on your Mac by default. Online searches send queries to the selected catalogs. Source scripts can access the network. Requesting a playback URL, streaming or downloading a track may share track details with the services involved.

**Anonymous app usage counts are off by default.** Miyuvo sends counts to the developer’s Products Insights service only if you opt in. These counts help improve features and reliability. Offline mode pauses reporting. Turn it off anytime under **设置 → 通用 → 隐私** (Settings → General → Privacy).

- **What’s counted** — Activity, return visits, the app version and macOS major version, feature use, LX playlist import and update download results, crashes and hangs. For example, Miyuvo counts successful and failed playback starts.
- **What’s excluded** — Audio, track names, playlist contents, listening history, search terms, file paths, device IDs, logs and crash reports.
- **Website** — The site and online guide separately count page views, broad traffic sources and download link clicks. These counts are on by default. Turn them off for this browser under **Privacy** in the website footer.

[Details and retention](docs/Guide.md#usage-counts-and-privacy) · [App events](Sources/Miyuvo/UsageCounts.swift) · [App reporting code](Sources/Miyuvo/Insights.swift) · [Website counting code](website/counts.js)

## Installation

1. Check **Apple menu → About This Mac**. The 4.7.5 download requires Apple silicon and macOS 14 or later. **The app interface is in Simplified Chinese.** The website is available in English and Chinese.
2. Get the DMG from [GitHub Releases](https://github.com/Doithoo/Miyuvo/releases/tag/v4.7.5). The build is ad hoc signed and **has not been notarized by Apple**. macOS may prevent it from opening. Verify the source and checksum before installing.
3. Quit any running copy, open the disk image and drag Miyuvo into Applications. Check for updates under Settings → Updates (设置 → 更新). No GitHub login is required.

<details>
<summary>Verify the SHA-256 checksum for 4.7.5</summary>

Run this command and compare its output with the [published checksums](https://github.com/Doithoo/Miyuvo/releases/download/v4.7.5/SHA256SUMS). If the values differ, do not install the file.

```sh
shasum -a 256 ~/Downloads/Miyuvo-4.7.5-arm64.dmg
```

`4a9a0a18dd2302701983e6cf201feb55184b66f0216aab32e3509bf32ea9b24b`

</details>

## Bring your playlists and sources

**No account required.** Drag in local music files, explore public Audius tracks or listen to SomaFM radio without installing LX Music or configuring a custom source.

To import playlists or custom sources, press <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>,</kbd> to open 播放音源与导入 (Playback Sources and Import). The same controls are available under 设置 → 播放 → 自定义音源.

- **From LX Music** — Under 从 LX 迁移, choose 导入 LX 歌单 for playlists or 读取 LX 音源 for source scripts. Miyuvo reads the LX data on this Mac without modifying it. Each app keeps its own copy, so later edits stay separate.
- **From a link** — Choose 从链接导入 and paste a direct HTTPS script URL, a GitHub file page or a link to an LX source list. Click 预览 to check the download domain, author and version before importing.
- **From a file** — Choose 选择脚本 and open a local UTF-8 JavaScript file (`.js`) or an LX source list (`user_api.json`).

**New sources start disabled.** Preview only checks format and syntax. Under 播放音源, select a script you trust and have permission to use. To add fallbacks, expand 备用音源, check the sources you want and use the arrows to set their order. If playback or a download fails with the primary source, Miyuvo tries the checked sources in order.

<details>
<summary>Why won’t some tracks play after I import a playlist?</summary>

A playlist contains track information. Importing it doesn’t copy audio files or transfer playback rights. Some catalogs only supply search results. Playback depends on your rights to the track, script compatibility and service availability. Miyuvo supports common LX desktop source APIs, but some scripts may not run.

Open Help → 播放音源配置指南 to check initialization or request a playback URL. Once you have a URL, try playing the track to confirm it works.

[Move from LX](https://doithoo.github.io/Miyuvo/guide-en.html#migration) · [Configure sources](https://doithoo.github.io/Miyuvo/guide-en.html#sources) · [Troubleshoot playback](https://doithoo.github.io/Miyuvo/guide-en.html#troubleshooting)

</details>

## Listening notes and feedback

[Read listening notes](https://github.com/Doithoo/Miyuvo/issues?q=is%3Aissue%20label%3Alistening-note) · [Write a review](https://github.com/Doithoo/Miyuvo/issues/new?template=review.md) · [Report a bug](https://github.com/Doithoo/Miyuvo/issues/new?template=bug.md) · [Suggest a feature](https://github.com/Doithoo/Miyuvo/issues/new?template=idea.md)

Only reviews with the author's permission will be quoted on the [website](https://doithoo.github.io/Miyuvo/en.html#feedback) with credit and a link to the original.

GitHub posts are public. Before posting feedback or sharing logs and screenshots with an AI tool, remove personal file paths, private playlists, scripts, credentials and URLs containing private parameters.

## Build from source

Miyuvo uses SwiftUI, AppKit and AVFoundation with no third-party Swift packages. With Xcode 26 or later, run these commands in the repository root.

```sh
swift test
./scripts/build.sh
open dist/Miyuvo.app
```

[Keyboard shortcuts](https://doithoo.github.io/Miyuvo/guide-en.html#shortcuts) · [Developer notes (Chinese)](docs/Guide.md#开发与验证) · [Website source](https://github.com/Doithoo/Miyuvo/tree/main/website)

## Copyright and license

Copyright © 2026 Miyuvo contributors

The player, source helper and website code use the [GNU Affero General Public License, version 3 only](LICENSE) (`AGPL-3.0-only`). Use, modification and commercial distribution are permitted. Distributors of binaries must provide corresponding source under the license. If you modify the software and your version supports remote network interaction, prominently offer users interacting with it remotely access to its corresponding source at no charge.

[Source for 4.7.5](https://github.com/Doithoo/Miyuvo/tree/v4.7.5) · [Build instructions](docs/Guide.md#开发与验证) · [Contributing](CONTRIBUTING.md)

Documentation prose uses [CC BY-SA 4.0](legal/CC-BY-SA-4.0.txt). See [licensing scope](RIGHTS.md#licensing-scope), [brand guidelines](TRADEMARKS.md#brand-guidelines) and [third-party notices](THIRD_PARTY_NOTICES.md). License obligations still apply to protected material reused through AI-assisted editing or repackaging. Check the [official repository](https://github.com/Doithoo/Miyuvo) to verify releases.

## Disclaimer

- Miyuvo is an independent player. The app ships without third-party source scripts. References to LX Music and music platforms describe features and compatibility and do not imply endorsement.
- Third-party music, lyrics, artwork and scripts belong to their respective rights holders. The project’s license grants no rights to that material. Follow applicable laws and service terms. Only play, download, export or share content as authorized.
- The software is provided as is. There is no guarantee that third-party scripts are safe, services will remain available or a particular track will play. See [LICENSE](LICENSE) for the warranty disclaimer and limitation of liability.
