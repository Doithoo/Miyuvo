"""Two static reading editions. Keep matching paragraphs under one chapter ID."""
from html import escape
import json
import re

FILES = ('guide.html', 'guide-en.html')

# A pair is a Chinese label and its English translation. Keep app labels in
# Chinese where it helps English readers find a control in the Mac interface.
CHAPTERS = [
    ('start', ('安装与初次使用', 'First steps'), [
        ('在苹果菜单中打开「关于本机」，确认 Mac 使用 Apple 芯片，系统为 macOS 14 或更高版本。Miyuvo 免费开源，应用界面为简体中文，无需注册。',
         'Choose About This Mac from the Apple menu. You’ll need Apple silicon and macOS 14 or later. Miyuvo is free and open source, with a Simplified Chinese interface. You can start without an account.'),
        ('从官方发行页下载 arm64.dmg，核对同页 SHA256SUMS 中的校验值。应用采用临时签名，未经 Apple 公证，首次打开可能受系统限制。校验不符请勿安装。',
         'Download the arm64.dmg file from the official release and compare its SHA-256 hash with SHA256SUMS on the same page. The app is ad hoc signed and hasn’t been notarized by Apple. macOS may block it. If the hashes differ, don’t install it.'),
        ('打开 DMG，把 Miyuvo 拖到「应用程序」，推出磁盘映像。首次打开时，可以添加本地音乐，或浏览 Audius 本周热榜。想稍后再选，可从「帮助 → 欢迎使用 Miyuvo」重新开始。',
         'Open the DMG, drag Miyuvo to Applications and eject the disk image. The welcome screen lets you add local music or explore the weekly Audius chart. Return to it anytime from Help → 欢迎使用 Miyuvo.'),
        ('升级时，在「设置 → 更新」检查新版本。仍在用 4.7.0 时，先关闭旧版的私有更新选项，或退出播放器后用新 DMG 替换原应用。',
         'Check for updates in 设置 → 更新. If you’re on 4.7.0, turn off the old private release option first, or quit Miyuvo and replace the app using the new DMG.'),
        ('「设置 → 通用 → 隐私」中的匿名使用统计默认关闭。经你同意才会发送活跃、回访、应用和系统版本、功能使用、播放、导入与更新结果、崩溃和卡顿次数。离线时暂停，不发送设备标识、曲目、搜索词、路径或日志。',
         'App counts are off by default in 设置 → 通用 → 隐私. With permission, Miyuvo counts activity, returns, versions, feature use, playback, imports, update results, crashes and hangs. Offline mode pauses counts. No device IDs, tracks, searches, paths or logs are included.'),
        ('播放器代码采用 AGPL-3.0-only。在「帮助 → 开源许可与源码」离线阅读许可全文，或打开当前版本的源码。',
         'The player code uses AGPL-3.0-only. Open Help → 开源许可与源码 to read the license offline or view the source for the installed version.'),
    ]),
    ('library', ('导入与播放', 'Local music'), [
        ('拖入文件或文件夹，或按 ⌘O 选择音乐。支持 Mac 能解码的 MP3、AAC、M4A、WAV、AIFF 和 FLAC 等格式。文件留在原处。移动文件后，在歌曲菜单里选「重新定位文件」。',
         'Drag in files or folders, or press ⌘O to choose music. Miyuvo plays formats your Mac can decode, including MP3, AAC, M4A, WAV, AIFF and FLAC. Files stay where they are. If you move one, select 重新定位文件 from its track menu to locate it again.'),
        ('单击选中一首，双击或按回车播放。点击行首播放键也能直接听。点爱心加入「我喜欢」，再点一次取消。点列标题排序，点「#」恢复原顺序。',
         'Click once to select a track, then press Return to play it. You can also double-click it or click the play button at the start of the row. Click the heart to add or remove a favorite. Sort by a column heading and click # to restore the original order.'),
        ('正常退出后，默认记住歌曲、队列和进度。再次打开时保持暂停，按空格续听。「最近播放」仅保留最近 30 首不同歌曲，播放次数单独保存。',
         'By default, quitting saves your song, queue and position. Press Space to resume after reopening. Recently Played keeps the last 30 distinct songs. Play counts are stored separately.'),
    ]),
    ('search', ('搜索与发现', 'Search and discovery'), [
        ('按 ⌘F，输入歌名或艺人后按回车。选「我的音乐」只查本机。选「综合」会把关键词发给五个平台，点结果旁的平台数量可切换版本。',
         'Press ⌘F, type a title or artist and press Return. 我的音乐 searches only your Mac. 综合 sends the query to five catalogs. Click the platform count next to a result to choose another version.'),
        ('在主页、歌单广场或排行榜的标题旁切换平台。Audius 提供公开曲目，「网络电台」里可以听 SomaFM。网易云、酷我、QQ 音乐和酷狗提供曲目信息，播放还需要你有权使用的兼容音源。',
         'Switch catalogs beside the title on Home, Playlists or Charts. Try public Audius tracks or a SomaFM station in 网络电台. NetEase, Kuwo, QQ Music and Kugou supply catalog information. Playback requires a compatible source you’re authorized to use.'),
        ('搜索历史默认关闭。可在搜索框下拉面板开启，仅在本机保留最近 12 条已提交的搜索。关闭会清空历史。',
         'Search history is off by default. Enable it in the search panel to keep the last 12 submitted queries locally. Turning it off clears them.'),
    ]),
    ('playlists', ('歌单与待播队列', 'Playlists and queue'), [
        ('按 ⌘N 新建歌单。将指针移到「我的歌单」旁，点加号还可以新建智能歌单。按艺人、专辑、来源、时长或下载状态设置规则，符合条件的歌曲会自动出现。',
         'Press ⌘N to create a playlist. Hover over 我的歌单 and use the plus button for a smart playlist. Set rules for artist, album, source, duration or download status. Matching tracks appear automatically.'),
        ('按住 ⌘ 点选多首，按住 Shift 连选，再拖入歌单。收藏在线歌单只保存当前可见的曲目信息。关注后点「检查更新」，可逐首确认要追加的歌曲。',
         'Use ⌘-click for individual tracks or Shift-click for a range, then drag them into a playlist. Saving an online playlist copies the available track information. Follow it and click 检查更新 to review new additions.'),
        ('右键选「下一首播放」或「加入队尾」。按 ⌘4 查看队列，拖动调整顺序。想保留这一晚的选曲，点「存为歌单」。再次按 ⌘4 返回。',
         'Right-click a track for 下一首播放 (play next) or 加入队尾 (add to end). Press ⌘4 to reorder the queue by dragging. Choose 存为歌单 to keep this selection as a playlist. Press ⌘4 again to return.'),
    ]),
    ('lyrics', ('沉浸播放与歌词', 'Now Playing and lyrics'), [
        ('点击底部封面或歌名，或按 ⌘ 回车展开正在播放。点右上角的波形图标，在光柱、立体、琴弦和极简之间切换。按 Esc 返回。',
         'Click the cover or title in the player bar, or press ⌘ Return to expand Now Playing. Use the waveform button at the top right to switch among light bars, 3D, strings and minimal mode. Press Esc to return.'),
        ('本地歌曲可把同名 UTF-8 歌词放在音乐旁，例如 Moon.flac 和 Moon.lrc。点某句跳到那一刻，滚动浏览后稍等就会恢复跟随。歌词设置可调整字号、对齐、译文和时间偏移。',
         'Put a UTF-8 lyric file beside the local track with the same base name, like Moon.flac and Moon.lrc. Click a line to jump to it. After scrolling, pause briefly to resume tracking. Lyric settings adjust size, alignment, translation and timing.'),
        ('从「文件 → 导出当前歌词」保存已载入的歌词。同步 LRC 保留校准后的时间轴，文本 TXT 只留文字。是否包含翻译取决于「显示译文」。按 ⇧⌘L 切换桌面歌词。',
         'Choose 文件 → 导出当前歌词 to save loaded lyrics. LRC keeps your adjusted timestamps. TXT saves plain text. 显示译文 controls whether translations are included. Press ⇧⌘L to toggle desktop lyrics.'),
    ]),
    ('moments', ('收藏与音乐足迹', 'Bookmarks and journal'), [
        ('遇到想再听一遍的段落，按 ⌘B 收藏当前时刻，也可右键收藏一句同步歌词。在「音乐足迹」点收藏即可回到那一刻。',
         'Press ⌘B to bookmark a moment, or right-click a synced lyric line to save it. Open 音乐足迹 and click the bookmark to listen from that point again.'),
        ('月历中带圆点的日期有收听记录。点一下看当天，再点一下回到整月。可以导出 PNG 月度回顾，也可以停用或清空记录。直播不计入足迹。',
         'Click a dotted date to see that day’s listening. Click again for the whole month. Export a monthly recap as a PNG, or disable or clear the journal. Live radio is excluded.'),
    ]),
    ('migration', ('从 LX 迁移', 'Move from LX'), [
        ('按 ⇧⌘, 打开「播放音源与导入」，选择「从 LX 迁移 → 导入 LX 歌单」。Miyuvo 只读访问本机 LX 数据，歌单独立保存。再次导入可补充新曲目，之后两边的编辑互不影响。',
         'Press ⇧⌘, to open 播放音源与导入. Choose 从 LX 迁移 → 导入 LX 歌单. Miyuvo reads the local LX library without changing it. Import again to add new songs. The two collections can be edited independently.'),
        ('歌单只包含曲目信息，不会转移音频或播放授权。如需迁移音源，单独点「读取 LX 音源」。新导入的脚本默认停用。Miyuvo 日常播放无需 LX 或它的缓存。',
         'Playlists carry track information only. Audio files and playback rights don’t transfer. To copy sources separately, choose 读取 LX 音源. Imported scripts start disabled. Miyuvo runs independently of LX and its cache.'),
    ]),
    ('sources', ('配置与切换音源', 'Playback sources'), [
        ('按 ⇧⌘, 进入「配置指南」。可选择本机脚本，或从链接导入。粘贴 HTTPS 脚本直链、GitHub 文件页或 LX 音源列表链接，点「预览」，核对最终域名、作者和版本。',
         'Press ⇧⌘, and choose 配置指南. Select a local script or import a link. Paste a direct HTTPS script URL, a GitHub file page or an LX source list URL. Click 预览 and check the final domain, author and version.'),
        ('预览只检查格式和语法。仅对可信且获授权的脚本选择「信任并启用」。脚本可以联网。「检查初始化」会运行脚本，「测试取址」还会发送显示的曲目信息。两项检查都不会播放或写入历史。',
         'Preview checks format and syntax only. Choose 信任并启用 only for trusted scripts you’re authorized to use. Scripts can access the network. 检查初始化 runs the script. 测试取址 also shares the displayed track details. Neither check plays audio or adds to history.'),
        ('在「设置 → 播放 → 备用音源」勾选可信备用项。用上下箭头排序，右键可置顶或置底。播放或下载失败时，将按顺序向备用项发送曲目信息，主音源不变。',
         'Under 设置 → 播放 → 备用音源, enable trusted fallbacks. Reorder with the arrows or right-click to move one to the top or bottom. On playback or download failure, checked sources receive track details in order. Your primary selection stays the same.'),
        ('点 ⓘ 查看来源。取消勾选仅停用备用项，点垃圾桶并确认才会移除。保留原件时，磁盘上的脚本仍在原处。含私人参数的链接不建议保存或分享。',
         'Click ⓘ to inspect the origin. Unchecking a fallback disables it. Click the trash button and confirm to remove it. Choose to keep the original file if needed. Avoid saving or sharing links containing private parameters.'),
    ]),
    ('downloads', ('下载与离线收听', 'Offline listening'), [
        ('只保存有权下载的音乐。在底部播放栏点下载，或在歌单里点「选择」批量操作。Audius 仅支持创作者开放下载的曲目。直播与本地文件会跳过。',
         'Save only music you have permission to download. Use the download button in the player bar or 选择 for a batch in a playlist. Audius downloads depend on the creator’s permission. Live radio and local files are skipped.'),
        ('按 ⌘5 查看「已下载」，可继续、取消或重试任务。默认目录为「音乐/Miyuvo」，可在设置里更改目录、音质和命名规则。「已下载」页面只播放本机文件，文件移走后可重新定位。',
         'Press ⌘5 for 已下载 to continue, cancel or retry tasks. Files default to Music/Miyuvo. Change the folder, quality or naming in settings. This view plays local copies only. If a file moved, use its menu to locate it again.'),
        ('离线模式会暂停下载。重开应用后可点「继续全部」。仅在来源、地址、音质及服务器都支持时从断点继续，否则会重新开始。',
         'Offline mode pauses downloads. After reopening, choose 继续全部. Resuming requires a matching source, address, quality and server support. Other tasks restart from the beginning.'),
    ]),
    ('controls', ('音效与快捷控制', 'Sound and controls'), [
        ('指向扬声器滚动调节音量，右键静音。点倍速选择 0.5× 至 2×，直播保持原速。在「设置 → 音效」调节五段均衡器、音量均衡和曲目衔接。',
         'Scroll over the speaker to change volume or right-click to mute. Click the speed to choose 0.5× to 2×. Radio stays at normal speed. In 设置 → 音效, adjust the five-band EQ, volume leveling and transitions.'),
        ('睡前点月亮，选择按分钟停止或「播完这首停止」。手动切歌会取消后者。点菜单栏的 M 音符打开小播放器，右键可直接切歌或静音。',
         'Click the moon to set a timer or choose 播完这首停止 to stop after this song. Changing tracks cancels that option. Click the M note in the menu bar for playback controls or right-click to skip or mute.'),
        ('在「设置 → 通用」决定关闭窗口时继续后台播放还是退出。按 ⌘Q 直接退出。在「帮助」和通用设置底部，可打开官网、在线指南与 GitHub 仓库。',
         'In 设置 → 通用, choose whether closing the window keeps music playing or quits the app. Press ⌘Q to quit directly. Help and the bottom of General settings link to the website, guide and GitHub.'),
    ]),
    ('backup', ('备份与设备同步', 'Backup and sync'), [
        ('在「设置 → 资料库」导出 JSON 备份。恢复之前先预览，选择合并或替换。完整备份含本地路径、历史和播放次数，请妥善保存。音乐文件另行备份。只分享一张歌单时，可右键单独导出。',
         'Export a JSON backup from 设置 → 资料库. Preview it before choosing merge or replace. Keep backups private as they include local paths, history and play counts. Back up audio files separately. Right-click a playlist to export it on its own.'),
        ('「设置 → 设备同步」默认关闭。两台 Mac 选择同一个受信任的专用共享文件夹，核对识别码，再分别点「配对并合并」。同步范围包括普通歌单和喜欢中的在线曲目，不含本地音乐、脚本、智能歌单或历史。',
         'Device sync (设置 → 设备同步) is off by default. On both Macs, pick the same trusted, dedicated shared folder, verify the device IDs and choose 配对并合并 on each. Sync covers online tracks in regular playlists and favorites. Local files, scripts, smart playlists and history stay on each Mac.'),
    ]),
    ('troubleshooting', ('播放与网络排查', 'Troubleshooting'), [
        ('搜得到却无法播放时，先核对曲目授权与平台。右键播放栏的封面或歌名，选「播放信息与诊断…」查看当前线路。遇到 403 或 404，检查服务状态、脚本兼容性，再尝试可信的备用音源。',
         'If a search result won’t play, check access and platform first. Right-click the cover or title and select 播放信息与诊断… to inspect the route. For 403 or 404 errors, check service availability and script compatibility before trying a trusted fallback.'),
        ('「设置 → 网络」默认跟随 macOS。若需 HTTP 代理，主机和端口分开填，仅支持免登录代理。点「测试连接」检查公开曲库，点「测试音源」验证所示歌曲的取址。点「应用」后只影响 Miyuvo 的新请求。',
         '设置 → 网络 follows macOS by default. For an HTTP proxy, enter host and port separately. It must work without a login. 测试连接 checks the public catalog. 测试音源 requests an address for the displayed song. Click 应用 to save changes for new Miyuvo requests.'),
        ('仍有问题时，在「帮助 → 反馈与建议」中描述操作步骤、系统和应用版本。GitHub 反馈公开可见，请先隐去账号、文件路径、私人链接和脚本。',
         'For further help, describe the steps, macOS and app versions in 帮助 → 反馈与建议. GitHub issues are public. Remove account details, file paths, private URLs and scripts before posting.'),
    ]),
    ('shortcuts', ('键盘快捷键', 'Keyboard shortcuts'), []),
]

SHORTCUTS = [
    ('⌘ F', '搜索音乐或设置', 'Search music or settings'),
    ('⌘ O', '导入音乐', 'Import music'),
    ('⌘ N', '新建歌单', 'New playlist'),
    ('⌘ 1 / 2 / 3', '主页、歌单广场、排行榜', 'Home, playlists, charts'),
    ('⌘ 4 / 5', '播放队列、已下载', 'Queue, downloads'),
    ('⌘ [ / ]', '返回、前进', 'Back, forward'),
    ('↑ ↓ / ↩', '选中歌曲、播放所选', 'Select, play selection'),
    ('⌘ P', '播放或暂停', 'Play or pause'),
    ('← / →', '后退、前进 10 秒（未输入文字时）', 'Seek 10 seconds outside text fields'),
    ('⌘ ← / →', '上一首、下一首', 'Previous, next track'),
    ('⌘ ↩', '展开或收起正在播放', 'Toggle Now Playing'),
    ('⌘ B', '收藏当前时刻', 'Bookmark this moment'),
    ('⇧ ⌘ L', '桌面歌词', 'Desktop lyrics'),
    ('⇧ ⌘ M', '迷你播放器', 'Mini player'),
    ('⌘ ,', '设置', 'Settings'),
    ('⇧ ⌘ ,', '播放音源与导入', 'Playback sources and import'),
]


def render(source, site, repo, version, english):
    lang = 'en' if english else 'zh-CN'
    home = 'en.html' if english else './'
    url = site + FILES[english]
    title = 'User guide' if english else '使用指南'
    heading = f'{title} · Miyuvo for Mac'
    description = ('Start listening on Mac. Learn how to add files, browse music, move from LX, set up sources, follow lyrics and back up your Miyuvo library.'
                   if english else '在 Mac 上开始使用 Miyuvo。学会导入本地音乐、从 LX 迁移歌单、配置音源、查看同步歌词、离线播放和备份资料库。')
    graph = {'@context': 'https://schema.org', '@type': 'TechArticle', 'headline': heading,
             'license': 'https://creativecommons.org/licenses/by-sa/4.0/',
             'copyrightHolder': {'@type': 'Organization', 'name': 'Miyuvo contributors'},
             'inLanguage': lang, 'url': url, 'description': description,
             'about': {'@type': 'SoftwareApplication', 'name': 'Miyuvo',
                       'license': f'{repo}/blob/v{version}/LICENSE',
                       'operatingSystem': 'macOS', 'softwareVersion': version},
             'hasPart': [{'@type': 'WebPageElement', 'name': label[english], 'url': url + '#' + key}
                         for key, label, _ in CHAPTERS]}

    def t(zh, en):
        return en if english else zh

    def symbol(name):
        return re.search(f'<symbol id="{name}".*?</symbol>', source, re.S)[0]

    figures = {
        'library': ('tracks', '在歌曲列表里按列排序', 'Sort your tracks by a column heading'),
        'lyrics': ('listening', '正在播放与同步歌词', 'Now Playing with synced lyrics'),
        'moments': ('journal', '按日回看音乐足迹', 'Explore the journal by day'),
    }
    nav, body = [], []
    for n, (key, label, paragraphs) in enumerate(CHAPTERS, 1):
        name = escape(label[english])
        nav.append(f'<a href="#{key}"><small>{n:02}</small>{name}</a>')
        body.append(f'<section id="{key}" tabindex="-1"><h2><small>{n:02}</small>{name}</h2>')
        body.extend(f'<p>{escape(p[english])}</p>' for p in paragraphs)
        if key in figures:
            asset, zh, en = figures[key]
            body.append(f'<figure><img width="1360" height="900" loading="lazy" '
                        f'src="assets/{asset}-dark.webp" alt="{t(zh, en)}"></figure>')
        if key == 'start':
            body.append(f'<a class="more" href="{repo}/releases/latest" target="_blank" rel="noopener noreferrer">'
                        f'{t("下载与校验文件", "Downloads and checksums")} ↗</a>')
            body.append(f'<a class="more" href="{repo}/tree/v{version}" target="_blank" rel="noopener noreferrer">'
                        f'{t("本版源码", "Source code")} ↗</a>')
            body.append(f'<p>{t("官网和指南将页面、来源类别和安装包点击按天汇总到开发者的 Products Insights，不发送来源网址、Cookie 或访客标识。浏览器仅在本地保存日期、当日首次来源或推广渠道类别及下载标记，用于按天去重。以下偏好保存在浏览器中，启用「请勿跟踪」或全局隐私控制后自动停止统计。", "The site and guide send page, source category and DMG click counts to the developer’s Products Insights without referring URLs, cookies or visitor IDs. Your browser stores the date, first source or campaign group and download flag for daily deduplication. Your preference stays in this browser. Do Not Track and Global Privacy Control disable counts.")}</p>')
            body.append(f'<label class="site-counts" hidden><input type="checkbox" id="site-counts">'
                        f'{t("允许此浏览器参与匿名网站统计", "Allow anonymous site counts in this browser")}</label>')
        if key == 'troubleshooting':
            body.append(f'<a class="more" href="{home}#feedback">{t("评价与反馈", "Reviews and feedback")} →</a>')
        if key == 'shortcuts':
            body.append('<dl>')
            for keys, zh, en in SHORTCUTS:
                body.append(f'<div><dt>{t(zh, en)}</dt><dd><kbd>{keys}</kbd></dd></div>')
            body.append('</dl>')
        body.append('</section>')

    contents = t('章节目录', 'Contents')
    search = t('搜索指南', 'Search the guide')
    return f"""<!doctype html>
<html lang="{lang}">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#09090b">
  <title>{heading}</title>
  <meta name="description" content="{description}">
  <link rel="canonical" href="{url}">
  <link rel="alternate" hreflang="zh-Hans" href="{site}{FILES[0]}">
  <link rel="alternate" hreflang="en" href="{site}{FILES[1]}">
  <link rel="alternate" hreflang="x-default" href="{site}{FILES[0]}">
  <meta property="og:url" content="{url}">
  <meta property="og:type" content="article">
  <meta property="og:title" content="{heading}">
  <meta property="og:description" content="{description}">
  <meta property="og:image" content="{site}assets/share{'-en' if english else ''}.jpg">
  <meta name="twitter:card" content="summary_large_image">
  <script type="application/ld+json">{json.dumps(graph, ensure_ascii=False)}</script>
  <link rel="icon" type="image/png" sizes="32x32" href="assets/favicon-32.png?v=2">
  <link rel="icon" type="image/svg+xml" sizes="any" href="assets/favicon.svg?v=2">
  <link rel="stylesheet" href="guide.css">
  <script defer src="guide.js"></script>
  <script defer src="counts.js"></script>
</head>
<body id="top">
  <svg width="0" height="0" aria-hidden="true" class="defs">{symbol('brand')}{symbol('globe')}</svg>
  <a class="skip" href="#start">{t('跳到正文', 'Skip to content')}</a>
  <header><div class="wrap">
    <a class="brand" href="{home}" aria-label="{t('返回 Miyuvo 官网', 'Back to Miyuvo')}"><svg aria-hidden="true"><use href="#brand"/></svg>Miyuvo</a>
    <a class="home" href="{home}">{t('返回官网', 'Overview')}</a>
    <a class="lang" href="{FILES[not english]}" hreflang="{t('en', 'zh-Hans')}" aria-label="{t('Switch to English', '切换到中文')}"><svg aria-hidden="true"><use href="#globe"/></svg>{t('EN', '中文')}</a>
  </div><div class="progress"></div></header>
  <main class="wrap">
    <div class="mast">
      <div class="disc" aria-hidden="true"><i></i></div>
      <div class="intro">
        <small>MIYUVO &nbsp; / &nbsp; MAC &nbsp;·&nbsp; {version}</small>
        <h1>{title}</h1>
        <p>{t('从导入第一首歌，到整理你的音乐收藏。', 'From your first song to your whole collection.')}</p>
      </div>
    </div>
    <div class="reader">
      <aside>
        <button type="button" aria-controls="contents" aria-expanded="false" hidden>{contents}<span></span></button>
        <nav id="contents" aria-label="{contents}">
          <label hidden><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="10" cy="10" r="7"/><path d="m15 15 6 6"/></svg>
            <input type="search" aria-label="{search}" placeholder="{search}" autocomplete="off">
          </label>
          {''.join(nav)}
          <p role="status" hidden>{t('没有匹配章节，试试其他关键词。', 'No matching chapters. Try another keyword.')}</p>
        </nav>
      </aside>
      <article>{''.join(body)}</article>
    </div>
  </main>
  <footer class="wrap">
    <a href="{home}">Miyuvo</a>
    <a href="{repo}/blob/main/RIGHTS.md" target="_blank" rel="noopener noreferrer">{t('指南正文', 'Guide text')} · CC BY-SA 4.0 ↗</a>
    <a href="{repo}" target="_blank" rel="noopener noreferrer">GitHub ↗</a>
    <a href="#top">{t('回到顶部', 'Back to top')} ↑</a>
  </footer>
</body>
</html>
"""
