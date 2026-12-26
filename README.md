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

## 第一次打开

**不用注册，也不需要安装 LX Music。** 可从欢迎页添加本地音乐、浏览 Audius 公开曲目，或打开 SomaFM 网络电台。已有 LX 歌单可以[迁移到 Miyuvo](https://doithoo.github.io/Miyuvo/guide.html#migration)，导入歌单不会转移音频文件或播放授权。

**搜到歌曲不一定能直接播放。** 部分平台只提供曲目信息。请从「帮助 → 播放音源配置指南」了解如何接入可信且有权使用的音源。在线服务和已启用的脚本可能收到搜索词或歌曲信息。资料库和听歌记录默认保存在 Mac 上，详见[项目与数据](docs/Guide.md#项目与数据)。

## 听后感与反馈

[浏览听后感](https://github.com/Doithoo/Miyuvo/issues?q=is%3Aissue%20label%3Alistening-note) · [写评价](https://github.com/Doithoo/Miyuvo/issues/new?template=review.md) · [报告问题](https://github.com/Doithoo/Miyuvo/issues/new?template=bug.md) · [提建议](https://github.com/Doithoo/Miyuvo/issues/new?template=idea.md)

也可以从「帮助 → 反馈与建议」进入。提交到 GitHub 的内容公开可见。[官网](https://doithoo.github.io/Miyuvo/#feedback)仅在作者同意后署名摘录评价并链接原文。

## 参与开发

Miyuvo 使用 SwiftUI、AppKit 和 AVFoundation 构建，无第三方 Swift 包依赖。使用 Xcode 26 或更新版本，在仓库根目录运行以下命令。

```sh
swift test
./scripts/build.sh
open dist/Miyuvo.app
```

[开发与验证](docs/Guide.md#开发与验证) · [网站源码](https://github.com/Doithoo/Miyuvo/tree/main/website) · [MIT 许可](LICENSE)

提交反馈前请移除个人路径、歌单、音源脚本和访问凭据。第三方音乐、封面、歌词和脚本的权利归各自权利人所有。
