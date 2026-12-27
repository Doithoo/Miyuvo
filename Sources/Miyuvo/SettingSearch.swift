import SwiftUI

// Each result has one stable destination, even when its advanced controls are collapsed.
enum Setting: CaseIterable {
  case appearance
  case local
  case pulse
  case style
  case tonearm
  case home
  case artists
  case albums
  case menu
  case close
  case offline
  case scope
  case browse
  case focus
  case clear
  case history
  case usageCounts
  case about
  case projectLinks
  case volume
  case loop
  case shuffle
  case buffer
  case queue
  case log
  case skip
  case devicePause
  case blocks
  case sourceImport
  case source
  case manage
  case quality
  case match
  case output
  case speed
  case transition
  case normalize
  case eq
  case translation
  case size
  case timing
  case alignment
  case ratio
  case desktop
  case locked
  case hidePaused
  case opacity
  case statusLyric
  case folder
  case grouped
  case naming
  case limit
  case downloadQuality
  case lrc
  case art
  case storage
  case audio
  case extras
  case cache
  case capacity
  case global
  case windowKeys
  case scroll
  case adding
  case duplicates
  case missing
  case backup
  case shared
  case pair
  case proxy
  case test
  case automatic
  case check
  private var entry: (SettingsTab, String, String) {
    switch self {
    case .appearance: (.general, "外观", "主题 跟随系统 明暗 浅色 深色")
    case .local: (.general, "本地音乐", "歌曲列表 专辑封面")
    case .pulse: (.general, "播放时显示音乐律动", "动效 波形")
    case .style: (.general, "沉浸播放样式", "沉浸式播放 黑胶 唱片 光柱 立体 三维 3D 立体光柱 水面 水波 水景 倒影 波纹 琴弦 极简")
    case .tonearm: (.general, "显示唱臂", "唱针 黑胶 唱片 沉浸播放 唱头")
    case .home:
      (.general, "自定义主页", "侧边栏与主页 为你精选中的卡片 恢复默认布局 继续收听 热门歌单 热门榜单 按场景听 最近常听 今日漫游 久未听见 收藏后未听 此刻心情")
    case .artists: (.general, "艺人", "侧边栏")
    case .albums: (.general, "专辑", "侧边栏")
    case .menu: (.general, "在菜单栏显示播放器", "快捷控制")
    case .close: (.general, "点击主窗口关闭按钮时", "后台继续播放 退出 每次询问")
    case .usageCounts: (.general, "参与匿名使用统计", "隐私 首次参与 活跃 回访 统计数据")
    case .offline: (.general, "离线播放", "断网")
    case .scope: (.general, "搜索范围", "曲库 综合搜索 我的音乐 网易云 酷我 酷狗 QQ音乐 Audius 搜索与浏览")
    case .browse: (.general, "浏览平台", "主页 歌单广场 排行榜 网易云 酷我 酷狗 QQ音乐 Audius")
    case .focus: (.general, "启动后聚焦搜索框", "")
    case .clear: (.general, "提交搜索后清空输入框", "")
    case .history: (.general, "搜索历史", "在本机保留最近12条搜索历史 清空搜索历史 搜索记录")
    case .about: (.general, "Miyuvo", "觅悠 版本")
    case .projectLinks: (.general, "官方网站与使用指南", "官网 产品网站 在线使用指南 用户指南 GitHub仓库 开源 源码")
    case .volume: (.playback, "音量", "播放音量 静音")
    case .loop: (.playback, "循环模式", "重复 单曲循环")
    case .shuffle: (.playback, "随机播放", "")
    case .buffer: (.playback, "提前缓冲下一首", "预加载")
    case .queue: (.playback, "退出时记住播放队列和进度", "恢复续播")
    case .log: (.playback, "播放诊断", "播放信息 本次运行 清空记录")
    case .skip: (.playback, "连播失败时跳到下一首", "连续播放 跳过")
    case .devicePause: (.playback, "输出设备切换或断开时暂停", "耳机")
    case .blocks: (.playback, "自动跳过的歌曲与艺人", "屏蔽 解除屏蔽")
    case .sourceImport: (.playback, "自定义音源", "选择脚本 从链接导入 在线导入 从LX迁移 导入LX歌单 读取LX音源")
    case .source: (.playback, "播放音源", "自定义音源 停用 主音源")
    case .manage: (.playback, "管理已导入的音源", "备用音源排序 音源顺序 音源优先级 上移 下移 置顶 置底 查看来源 移除当前音源 移除脚本")
    case .quality: (.playback, "首选音质", "播放音质 128kbps 320kbps FLAC")
    case .match: (.playback, "原平台失败时匹配其他曲库的同一版本", "跨平台")
    case .output: (.sound, "音频设备", "播放输出 输出设备 跟随系统")
    case .speed: (.sound, "播放速度", "倍速 变速")
    case .transition: (.sound, "曲目衔接", "过渡时长 交叉渐变 无缝 淡入淡出")
    case .normalize: (.sound, "音量均衡", "响度")
    case .eq: (.sound, "五段均衡器", "EQ 平直 人声 低音 明亮 自定义 80Hz 300Hz 1kHz 3.5kHz 10kHz")
    case .translation: (.lyrics, "显示同一时间的译文", "翻译 双语 通用歌词")
    case .size: (.lyrics, "字号", "歌词大小 字体")
    case .timing: (.lyrics, "当前歌曲校准", "歌词时间 同步歌词 偏移")
    case .alignment: (.lyrics, "对齐", "沉浸页 左对齐 居中 右对齐")
    case .ratio: (.lyrics, "译文字号", "沉浸页 比例")
    case .desktop: (.lyrics, "显示桌面歌词", "")
    case .locked: (.lyrics, "锁定并允许鼠标穿透", "桌面歌词")
    case .hidePaused: (.lyrics, "暂停时隐藏", "桌面歌词")
    case .opacity: (.lyrics, "背景不透明度", "桌面歌词")
    case .statusLyric: (.lyrics, "显示当前歌词", "菜单栏")
    case .folder: (.downloads, "保存位置", "下载目录 更改文件夹")
    case .grouped: (.downloads, "按歌单名称创建子文件夹", "")
    case .naming: (.downloads, "文件命名", "歌曲名 艺人")
    case .limit: (.downloads, "同时下载", "下载任务")
    case .downloadQuality: (.downloads, "自定义音源音质", "下载音质 128kbps 320kbps FLAC")
    case .lrc: (.downloads, "一并保存同步歌词（LRC）", "歌词")
    case .art: (.downloads, "一并保存封面（JPG）", "")
    case .storage: (.downloads, "封面缓存", "储存空间")
    case .audio: (.downloads, "音频", "已下载 离线音乐")
    case .extras: (.downloads, "歌词与附带封面", "")
    case .cache: (.downloads, "网络响应缓存", "")
    case .capacity: (.downloads, "下载目录可用空间", "存储空间")
    case .global: (.keys, "启用全局快捷键", "录制 按键 播放或暂停 上一首 下一首 恢复默认")
    case .windowKeys: (.keys, "窗口内快捷键", "空格 方向键 快退 快进 展开 收起 播放队列")
    case .scroll: (.library, "记住歌单位置、排序和筛选条件", "")
    case .adding: (.library, "新添加的歌曲放在歌单顶部", "")
    case .duplicates: (.library, "查找重复歌曲", "资料库管理 查重")
    case .missing: (.library, "检查丢失文件", "资料库管理 失效文件")
    case .backup: (.library, "备份与恢复", "导出资料库 从备份恢复 查看自动备份 导入")
    case .shared: (.sync, "通过共享文件夹同步", "本机识别码 共享当前在线歌曲和进度 选择共享文件夹 立即同步 停止同步 iCloud")
    case .pair: (.sync, "配对设备", "识别码 配对并合并 续听")
    case .proxy: (.network, "代理方式", "HTTP代理 服务器 端口 跟随系统 直连 网络连接")
    case .test: (.network, "连接测试", "测试连接 测试音源 Audius")
    case .automatic: (.updates, "每天自动检查并下载更新", "升级")
    case .check: (.updates, "检查更新", "版本 安装并重新打开 GitHub 发行说明")
    }
  }
  var title: String { entry.1 }
  var tab: SettingsTab { entry.0 }
  static func results(_ term: String) -> [Setting] {
    func compact(_ text: String) -> String {
      text.lowercased().filter { !$0.isWhitespace && !"…›".contains($0) }
    }
    let query = compact(term)
    guard !query.isEmpty else { return [] }
    var ranked = Array(repeating: [Setting](), count: 4)
    for item in allCases {
      let (tab, title, aliases) = item.entry
      let name = compact(title)
      if name == query {
        ranked[0].append(item)
      } else if name.contains(query) {
        ranked[1].append(item)
      } else if aliases.split(separator: " ").contains(where: {
        compact(String($0)).contains(query)
      }) {
        ranked[2].append(item)
      } else if compact(tab.item.0 + title).contains(query) {
        ranked[3].append(item)
      }
    }
    return ranked.flatMap { $0 }
  }
}

private struct SpotlightKey: EnvironmentKey {
  static let defaultValue: Setting? = nil
}
extension EnvironmentValues {
  var settingSpotlight: Setting? {
    get { self[SpotlightKey.self] }
    set { self[SpotlightKey.self] = newValue }
  }
}

private struct SettingRow: ViewModifier {
  @Environment(\.settingSpotlight) var destination
  let item: Setting
  func body(content: Self.Content) -> some View {
    content.overlay {
      if item == destination {
        RoundedRectangle(cornerRadius: 7).strokeBorder(
          Color.accentColor.opacity(0.75), lineWidth: 1.5
        )
        .padding(-4).allowsHitTesting(false).accessibilityHidden(true)
      }
    }.id(item)
  }
}
extension View {
  func setting(_ item: Setting) -> some View { modifier(SettingRow(item: item)) }
}

// While there is an unapplied change, intercept all native close requests,
// including Command-W. Forward the other window events to SwiftUI.
struct DraftCloseGuard: NSViewRepresentable {
  let discard: () -> Void
  func makeNSView(context: Context) -> Hook { Hook() }
  func updateNSView(_ view: Hook, context: Context) {
    view.discard = discard
    view.install()
  }
  static func dismantleNSView(_ view: Hook, coordinator: ()) { view.restore() }
  final class Hook: NSView, NSWindowDelegate {
    private weak var original: NSWindowDelegate?
    private weak var guardedWindow: NSWindow?
    var discard: (() -> Void)?
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      install()
    }
    func install() {
      if window !== guardedWindow { restore() }
      guard let window, window.delegate !== self else { return }
      guardedWindow = window
      original = window.delegate
      window.delegate = self
    }
    func restore() {
      if let guardedWindow, guardedWindow.delegate === self { guardedWindow.delegate = original }
      guardedWindow = nil
      original = nil
    }
    override func responds(to selector: Selector!) -> Bool {
      super.responds(to: selector) || original?.responds(to: selector) == true
    }
    override func forwardingTarget(for selector: Selector!) -> Any? {
      if original?.responds(to: selector) == true { return original }
      return super.forwardingTarget(for: selector)
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
      guard sender.attachedSheet == nil else { return false }
      let alert = NSAlert()
      alert.messageText = "网络设置尚未应用"
      alert.informativeText = "关闭会丢弃这次编辑，当前网络配置保持不变。"
      alert.addButton(withTitle: "继续编辑").keyEquivalent = "\u{1b}"
      alert.addButton(withTitle: "丢弃并关闭")
      alert.beginSheetModal(for: sender) { [weak self, weak sender] response in
        guard response == .alertSecondButtonReturn, let self, let sender else { return }
        self.restore()
        self.discard?()
        DispatchQueue.main.async { sender.close() }
      }
      return false
    }
  }
}
