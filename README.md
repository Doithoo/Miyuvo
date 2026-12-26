[![Miyuvo · 觅悠，Mac 原生音乐播放器](https://doithoo.github.io/Miyuvo/assets/miyuvo.jpg)](https://doithoo.github.io/Miyuvo/)

<h1 align="center">Miyuvo 觅悠</h1>

<p align="center">免费开源的 Mac 原生音乐播放器。<br>把唱片留在桌面，把喜欢的那一句留在歌里。</p>

<p align="center">
  <strong><a href="https://github.com/Doithoo/Miyuvo/releases/download/v4.7.2/Miyuvo-4.7.2-arm64.dmg">下载 Mac 版 ↓</a></strong> ·
  <a href="https://doithoo.github.io/Miyuvo/">在线试听 ↗</a> ·
  <a href="https://doithoo.github.io/Miyuvo/guide.html">使用指南</a> ·
  <a href="README.en.md">English</a>
</p>

<p align="center"><sub>4.7.2　·　Apple Silicon　·　macOS 14+　·　4.3 MiB</sub></p>

## 从一首歌开始

把文件夹拖进窗口，双击一首歌，点底栏封面。黑胶开始转，歌词跟着走。听到喜欢的那一秒，按 <kbd>⌘</kbd> <kbd>B</kbd>。以后打开「音乐足迹」，就能从那一刻重听。

<a href="https://doithoo.github.io/Miyuvo/#features">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://doithoo.github.io/Miyuvo/assets/player-dark.jpg">
    <img alt="Miyuvo 沉浸播放窗口，黑胶唱片和逐句同步歌词并排显示" src="https://doithoo.github.io/Miyuvo/assets/player-light.jpg" width="100%">
  </picture>
</a>

**[跟着歌词听](https://doithoo.github.io/Miyuvo/#features)**<br>
点击一句跳转，手动浏览后自动跟随。可校准时间、切换译文、导出 LRC 或 TXT。

**[整理自己的歌](https://doithoo.github.io/Miyuvo/#library)**<br>
用拼音、首字母或歌词查找。按艺人、时长和下载状态建智能歌单，按日期回看音乐足迹。

**[看见节奏](https://doithoo.github.io/Miyuvo/#visual)**<br>
在光柱、立体、琴弦和极简之间切换。关掉主窗口，仍可从菜单栏控制播放。

**[调出喜欢的声音](https://doithoo.github.io/Miyuvo/#sound)**<br>
为兼容的本地和已下载文件调节五段均衡器。可选择无缝播放、交叉渐变和独立输出设备。

**[离线听歌](https://doithoo.github.io/Miyuvo/#everyday)**<br>
直接听本地文件，或保存音源允许下载且你有权使用的歌曲。离线时从「已下载」播放。

## 安装

1. 在苹果菜单的「关于本机」确认是 **Apple 芯片、macOS 14 或更高版本**。当前安装包为 arm64，应用界面为简体中文。
2. 从 [GitHub Releases 下载 4.7.2 DMG](https://github.com/Doithoo/Miyuvo/releases/tag/v4.7.2)。应用使用临时签名，**未经 Apple 公证**，首次打开可能受系统限制。请先确认来源和校验值。
3. 打开 DMG，把 Miyuvo 拖到「应用程序」。升级前请先退出旧版。之后在「设置 → 更新」直接检查新版本，无需登录。

<details>
<summary>核对 4.7.2 安装包的 SHA-256</summary>

若安装包保存在默认下载目录，在终端运行以下命令，与 [发行页校验文件](https://github.com/Doithoo/Miyuvo/releases/download/v4.7.2/SHA256SUMS) 比对。校验不符请勿安装。

```sh
shasum -a 256 ~/Downloads/Miyuvo-4.7.2-arm64.dmg
```

`36ead3fd6bbd6e571b0ca84d9affa25198a3266f01ba76927ab73eeba24cc4c5`

</details>

[使用指南](https://doithoo.github.io/Miyuvo/guide.html) · [常用快捷键](https://doithoo.github.io/Miyuvo/guide.html#shortcuts) · [更新日志](CHANGELOG.md)

## 为什么做 Miyuvo

我在 Mac 上用 LX Music 听歌时，很喜欢自由选择音源的体验。后来想换一款界面更简洁、操作更贴近 macOS 的播放器，又想带上自己一首首攒下的歌单和用惯的音源。于是，我做了 Miyuvo。

**无需注册，音源由你选择。** 第一次用 Miyuvo，可以直接拖入本地音乐、浏览 Audius 公开曲目或收听 SomaFM 电台。这些功能无需安装 LX Music 或另配音源。

## 带上你的歌单和音源

按 <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>,</kbd> 打开「播放音源与导入」，也可以在「设置 → 播放 → 自定义音源」中操作。

- **从 LX Music 迁移**　展开「从 LX 迁移」，按需选择「导入 LX 歌单」或「读取 LX 音源」。Miyuvo 只读访问这台 Mac 上的 LX 数据，导入后独立保存，后续编辑互不影响。
- **从链接导入**　粘贴 HTTPS 脚本直链、GitHub 文件页或 LX 音源列表链接。点「预览」，核对下载域名、作者和版本后再导入。
- **从文件导入**　点「选择脚本」，打开本地的 UTF-8 JavaScript 文件（`.js`）或 LX 格式的音源列表（`user_api.json`）。

**新音源默认停用。** 预览只能检查格式和语法，请在「播放音源」中选择你信任且有权使用的脚本。展开「备用音源」，勾选并用上下箭头排序。主音源播放或下载失败时，Miyuvo 会依次尝试已勾选的备用项。

<details>
<summary>歌单已导入，为什么有些歌还不能播放？</summary>

歌单记录曲目信息，导入时不会复制音频或转移播放授权。部分在线平台也只提供搜索结果。能否播放取决于曲目授权、脚本兼容性和服务状态。Miyuvo 支持常用的 LX 桌面音源接口，部分脚本可能无法运行。

打开「帮助 → 播放音源配置指南」，按提示检查初始化或测试取址。取得地址后仍需实际播放确认。

[迁移歌单](https://doithoo.github.io/Miyuvo/guide.html#migration) · [配置音源](https://doithoo.github.io/Miyuvo/guide.html#sources) · [播放与网络排查](https://doithoo.github.io/Miyuvo/guide.html#troubleshooting)

</details>

**隐私提示**　资料库和收听记录默认保存在这台 Mac 上。在线搜索会向所选平台发送关键词。音源脚本可以联网，测试取址、播放或下载时，相关服务可能收到曲目信息。[了解数据如何使用](docs/Guide.md#项目与数据)

## 听后感与反馈

[浏览听后感](https://github.com/Doithoo/Miyuvo/issues?q=is%3Aissue%20label%3Alistening-note) · [写评价](https://github.com/Doithoo/Miyuvo/issues/new?template=review.md) · [报告问题](https://github.com/Doithoo/Miyuvo/issues/new?template=bug.md) · [提建议](https://github.com/Doithoo/Miyuvo/issues/new?template=idea.md)

也可以从「帮助 → 反馈与建议」进入。[官网](https://doithoo.github.io/Miyuvo/#feedback)仅在作者同意后署名摘录评价并链接原文。

GitHub 上的反馈公开可见。提交反馈或把日志、截图交给 AI 工具前，请先移除个人路径、私人歌单、脚本、访问凭据和带有私人参数的链接。

## 参与开发

Miyuvo 使用 SwiftUI、AppKit 和 AVFoundation 构建，无第三方 Swift 包依赖。使用 Xcode 26 或更新版本，在仓库根目录运行以下命令。

```sh
swift test
./scripts/build.sh
open dist/Miyuvo.app
```

[开发与验证](docs/Guide.md#开发与验证) · [网站源码](https://github.com/Doithoo/Miyuvo/tree/main/website)

## 版权与开源许可

Copyright © 2026 Miyuvo contributors

本项目的代码、文档和原创素材采用 [MIT 许可证](LICENSE)，允许使用、修改、分发和商用。**所有包含本软件或其实质性部分的副本，都须保留原版权声明和许可声明。** 这一要求也适用于经 AI 辅助修改、翻译或重新打包后仍包含上述内容的副本。

**识别官方版本**　请以 [Doithoo/Miyuvo](https://github.com/Doithoo/Miyuvo) 和[官方网站](https://doithoo.github.io/Miyuvo/)为准。发布独立修改版时，建议注明项目来源、维护者和主要改动，并使用易于区分的名称与图标，以免用户误认为是官方发布或推荐的版本。这些建议不改变 MIT 许可条款。

## 免责声明

- Miyuvo 是独立开发的播放器，未内置第三方音源脚本。提及 LX Music 和各音乐平台仅为说明功能与兼容性，不代表相关项目或平台认可或推荐 Miyuvo。
- 第三方音乐、歌词、封面和脚本的权利归各自权利人所有。项目的开源许可不授予这些内容的使用权。请遵守适用法律和服务条款，仅在授权范围内播放、下载、导出或分享。
- 软件按现状提供，不保证第三方脚本安全、服务持续可用或特定曲目能够播放。有关担保与责任限制，请参阅 [LICENSE](LICENSE)。
