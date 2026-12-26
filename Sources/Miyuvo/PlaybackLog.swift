import SwiftUI

struct PlaybackAttempt: Identifiable {
  let id = UUID()
  let date = Date()
  let name, stage, result: String
  static func reason(_ error: Error) -> String {
    let text = error.localizedDescription
    if error is URLError { return "连接失败" }
    for code in [429, 403, 404, 500, 502, 503, 504] where text.contains("HTTP " + String(code)) {
      return "HTTP " + String(code)
    }
    if text.contains("超时") { return "请求超时" }
    if text.contains("不支持原曲平台") { return "不支持当前平台" }
    if text.contains("检查网络") { return "请检查代理或网络" }
    return "未取得可用地址"
  }
  var label: String {
    [name, stage, result].map { value in
      let text = String(value.prefix(96))
      return text.contains("://") || text.contains("?") || text.contains("=") ? "已隐藏" : text
    }.joined(separator: " · ")
  }
}
extension Resolution.Stream {
  var support: String { Self.supportDescription(platforms) }
  static func supportDescription(_ platforms: [String]) -> String {
    let known = platforms.compactMap {
      ["wy": "网易云", "kw": "酷我", "kg": "酷狗", "tx": "QQ音乐", "mg": "咪咕"][$0]
    }
    return known.isEmpty ? "" : " · 声明支持 " + known.joined(separator: "、")
  }
}
struct PlaybackLog: View {
  @Environment(Library.self) var lib
  var body: some View {
    DisclosureGroup("本次运行 · \(lib.attempts.count) 条记录") {
      if lib.attempts.isEmpty {
        Text("暂无记录").foregroundStyle(.secondary)
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 7) {
            ForEach(lib.attempts) { event in
              HStack(alignment: .firstTextBaseline) {
                Text(event.date, style: .time).monospacedDigit().foregroundStyle(.secondary)
                Text(event.label).fixedSize(horizontal: false, vertical: true)
              }
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxHeight: 175)
        Button("清空记录") { lib.attempts.removeAll() }
      }
    }.font(.callout)
  }
}
struct PlaybackInformation: View {
  @Environment(Player.self) var player
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Text("播放信息").font(.headline)
      ForEach(player.playbackDetails, id: \.self) { Text($0).foregroundStyle(.secondary) }
      Divider()
      PlaybackLog()
    }.padding(18).frame(width: 340)
  }
}
