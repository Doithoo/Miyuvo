import SwiftUI

struct QueuePanel: View {
  @Environment(Player.self) var player
  @Environment(Library.self) var lib
  @State private var history = false
  @State private var target: Int?
  @State private var token = UUID().uuidString
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("播放队列").font(.title3.bold())
        Spacer()
        Menu {
          Button("查看完整队列") {
            lib.queuePanel = false
            lib.go(.queue)
          }
          Button("存为歌单…") { lib.beginPlaylist(player.queue) }.disabled(player.queue.isEmpty)
          Button("仅保留当前歌曲") { player.onlyCurrent() }.disabled(player.queue.count < 2)
          Button("恢复上一个队列") { player.restorePrevious() }.disabled(player.previousQueue == nil)
        } label: {
          Image(systemName: "ellipsis")
        }.menuIndicator(.hidden).fixedSize()
        Glyph("xmark", "收起队列", 12) { lib.toggleQueue() }
      }
      if let song = player.current {
        VStack(alignment: .leading, spacing: 4) {
          item(song).onTapGesture { lib.listening.toggle() }
          Text(player.origin).font(.caption).foregroundStyle(.secondary).lineLimit(1).hoverHint(
            player.origin)
        }
      }
      Picker("队列", selection: $history) {
        Text("接下来").tag(false)
        Text("最近播放").tag(true)
      }.labelsHidden().pickerStyle(.segmented)
      ScrollView {
        LazyVStack(spacing: 6) {
          if history {
            ForEach(lib.data.recent) { song in
              item(song).onTapGesture(count: 2) { player.play([song]) }
                .contextMenu { Button("下一首播放") { player.enqueue(song) } }
            }
          } else {
            let slots = player.nextPositions
            if slots.isEmpty {
              Text(player.stopAfterTrack ? "播完这首停止" : player.loop == .one ? "单曲循环" : "把歌曲拖到这里")
                .foregroundStyle(.secondary).padding(.top, 28)
            }
            ForEach(slots, id: \.self) { i in
              if player.queue.indices.contains(i) {
                item(player.queue[i]).onTapGesture(count: 2) { player.select(i) }
                  .contextMenu {
                    Button("优先播放") { player.prioritize(i) }
                    Button("从队列移除") { player.remove(at: i) }
                  }.draggable(token + String(i))
                  .background(
                    target == i ? Color.accentColor.opacity(0.12) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8)
                  )
                  .overlay(alignment: .top) {
                    if target == i { Rectangle().fill(Color.accentColor).frame(height: 2) }
                  }
                  .dropDestination(for: String.self) { keys, _ in
                    guard let key = keys.first else { return false }
                    if key == lib.dragKey {
                      player.insert(lib.dragged, before: i)
                      return true
                    }
                    guard key.hasPrefix(token), let n = Int(key.dropFirst(token.count)) else {
                      return false
                    }
                    player.reorder(n, before: i)
                    return true
                  } isTargeted: { over in
                    target = over ? i : nil
                  }
              }
            }
            if let last = slots.last {
              Rectangle().fill(target == -1 ? Color.accentColor : Color.clear).frame(height: 2)
                .padding(.vertical, 9).contentShape(Rectangle())
                .dropDestination(for: String.self) { keys, _ in
                  guard let key = keys.first else { return false }
                  if key == lib.dragKey {
                    player.insert(lib.dragged, before: last, after: true)
                    return true
                  }
                  guard key.hasPrefix(token), let i = Int(key.dropFirst(token.count)) else {
                    return false
                  }
                  player.reorder(i, before: last, after: true)
                  return true
                } isTargeted: { over in
                  target = over ? -1 : nil
                }
            }
            if slots.count == 100 {
              Text("预览接下来的 100 首").font(.caption).foregroundStyle(.secondary)
            }
          }
        }
      }
    }.padding(16).frame(width: 268).background(.background)
      .dropDestination(for: String.self) { keys, _ in
        guard keys.first == lib.dragKey else { return false }
        player.append(lib.dragged)
        return true
      }
  }
  func item(_ song: Song) -> some View {
    HStack(spacing: 10) {
      Cover(song.art, 6, seed: song.coverSeed).frame(width: 38, height: 38)
      VStack(alignment: .leading, spacing: 3) {
        Text(song.name).fontWeight(.medium)
        Text(song.artist).font(.callout).foregroundStyle(.secondary)
      }.frame(maxWidth: .infinity, alignment: .leading)
      Text(song.live ? "直播" : clock(song.duration)).font(.caption).monospacedDigit()
        .foregroundStyle(.secondary)
    }.lineLimit(1).padding(.vertical, 3).contentShape(Rectangle())
  }
}
