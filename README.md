[![Miyuvo · 觅悠，Mac 原生音乐播放器](https://doithoo.github.io/Miyuvo/assets/miyuvo.jpg)](https://doithoo.github.io/Miyuvo/)

<h1 align="center">Miyuvo 觅悠</h1>

<p align="center">免费开源的 Mac 原生音乐播放器。<br>把唱片留在桌面，把喜欢的那一句留在歌里。</p>

<p align="center">
  <strong><a href="https://github.com/Doithoo/Miyuvo/releases/download/v4.7.5/Miyuvo-4.7.5-arm64.dmg">下载 Mac 版 ↓</a></strong> ·
  <a href="https://doithoo.github.io/Miyuvo/">在线试听 ↗</a> ·
  <a href="https://doithoo.github.io/Miyuvo/guide.html">使用指南</a> ·
  <a href="#隐私与数据收集">隐私</a> ·
  <a href="README.en.md">English</a>
</p>

<p align="center"><sub>4.7.5　·　Apple Silicon　·　macOS 14+　·　4.3 MiB</sub></p>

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

## 隐私与数据收集

资料库、歌单和收听记录默认保存在你的 Mac 上。在线搜索会把关键词发给所选平台。音源脚本可以联网，测试取址、在线播放或下载时，相关服务可能收到曲目信息。

**应用内的匿名使用统计默认关闭。** 只有你同意后，Miyuvo 才会向开发者的 Products Insights 发送统计，帮助改进功能和稳定性。离线播放模式下暂停发送，你可以随时在「设置 → 通用 → 隐私」中关闭「参与匿名使用统计」。

- **统计内容**　活跃与回访、应用版本和 macOS 大版本、功能使用情况、LX 歌单导入和更新下载结果，以及崩溃和卡顿次数。例如，播放器会分别统计起播成功和失败的次数。
- **统计不包含**　音频、曲名、歌单内容、收听记录、搜索词、文件路径、设备标识、日志或崩溃报告。
- **官网统计**　官网和在线指南单独统计页面浏览、来源类别和下载链接点击，默认开启。可在官网页脚的「隐私说明」中为当前浏览器关闭。

[统计细节与保留期限](docs/Guide.md#匿名使用统计) · [统计项目](Sources/Miyuvo/UsageCounts.swift) · [应用统计源码](Sources/Miyuvo/Insights.swift) · [官网统计源码](website/counts.js)

## 安装

1. 在苹果菜单的「关于本机」确认是 **Apple 芯片、macOS 14 或更高版本**。当前安装包为 arm64，应用界面为简体中文。
2. 从 [GitHub Releases 下载 4.7.5 DMG](https://github.com/Doithoo/Miyuvo/releases/tag/v4.7.5)。应用使用临时签名，**未经 Apple 公证**，首次打开可能受系统限制。请先确认来源和校验值。
3. 打开 DMG，把 Miyuvo 拖到「应用程序」。升级前请先退出旧版。之后在「设置 → 更新」直接检查新版本，无需登录。

<details>
<summary>核对 4.7.5 安装包的 SHA-256</summary>

若安装包保存在默认下载目录，在终端运行以下命令，与 [发行页校验文件](https://github.com/Doithoo/Miyuvo/releases/download/v4.7.5/SHA256SUMS) 比对。校验不符请勿安装。

```sh
shasum -a 256 ~/Downloads/Miyuvo-4.7.5-arm64.dmg
```

`4a9a0a18dd2302701983e6cf201feb55184b66f0216aab32e3509bf32ea9b24b`

</details>

[使用指南](https://doithoo.github.io/Miyuvo/guide.html) · [常用快捷键](https://doithoo.github.io/Miyuvo/guide.html#shortcuts) · [更新日志](CHANGELOG.md)

## 带上你的歌单和音源

**无需注册，打开就能听。** 你可以直接拖入本地音乐、浏览 Audius 公开曲目或收听 SomaFM 电台，不必安装 LX Music 或另配音源。

要导入已有歌单或自定义音源，按 <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>,</kbd> 打开「播放音源与导入」，也可以在「设置 → 播放 → 自定义音源」中操作。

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

播放器、辅助进程和网站代码采用 [GNU AGPL 第 3 版](LICENSE)（`AGPL-3.0-only`）。可免费使用、修改和商用。分发安装包须按许可提供对应源码。若修改版支持远程网络交互，须向通过网络与该版本交互的用户显著提供免费获取对应源码的途径。

[4.7.5 对应源码](https://github.com/Doithoo/Miyuvo/tree/v4.7.5) · [构建说明](docs/Guide.md#开发与验证) · [贡献指南](CONTRIBUTING.md)

文档正文采用 [CC BY-SA 4.0](legal/CC-BY-SA-4.0.txt)。请查阅[素材与版权说明](RIGHTS.md)、[品牌使用规范](TRADEMARKS.md)和[第三方说明](THIRD_PARTY_NOTICES.md)。通过 AI 修改或重新打包时，仍须遵守所复用内容的许可。请从[官方仓库](https://github.com/Doithoo/Miyuvo)核对发行来源。

## 免责声明

- Miyuvo 是独立开发的播放器，未内置第三方音源脚本。提及 LX Music 和各音乐平台仅为说明功能与兼容性，不代表相关项目或平台认可或推荐 Miyuvo。
- 第三方音乐、歌词、封面和脚本的权利归各自权利人所有。项目的开源许可不授予这些内容的使用权。请遵守适用法律和服务条款，仅在授权范围内播放、下载、导出或分享。
- 软件按现状提供，不保证第三方脚本安全、服务持续可用或特定曲目能够播放。有关担保与责任限制，请参阅 [LICENSE](LICENSE)。
