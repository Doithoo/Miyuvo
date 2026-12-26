import SwiftUI

struct QueuePanel: View {
  @Environment(Player.self) var player
  @Environment(Library.self) var lib
  @State private var history = false
  @State private var target: Int?
  @State private var token = UUID().uuidString
  @Environment(\.activeAccent) private var accent
  @FocusState private var focused: Bool
  @State private var selection: TrackSelection?
  @State private var hovered: TrackSelection?
  @State private var anchor: TrackSelection?

  private func play(_ target: TrackSelection) {
    let songs = history ? lib.data.recent : player.queue
    guard target.resolved(in: songs, queue: true) != nil else { return }
    if history { player.play([songs[target.position]]) } else { player.select(target.position) }
  }
  private func selectable(_ song: Song, _ index: Int) -> some View {
    let row = TrackSelection(id: song.id, position: index)
    return item(song)
      .padding(.horizontal, 5)
      .background(
        selection == row
          ? accent.opacity(hovered == row ? 0.17 : 0.12)
          : Color.primary.opacity(hovered == row ? 0.055 : 0), in: RoundedRectangle(cornerRadius: 7)
      )
      .onHover { over in
        if over { hovered = row } else if hovered == row { hovered = nil }
      }
      .trackGestures(
        selected: selection == row,
        select: {
          focused = true
          selection = row
        }, play: { play(row) }
      )
      .id(row)
  }

  var body: some View {
    let slots = history ? Array(lib.data.recent.indices) : player.nextPositions
    let tracks = history ? lib.data.recent : player.queue
    let rows = slots.compactMap { i in
      tracks.indices.contains(i) ? TrackSelection(id: tracks[i].id, position: i) : nil
    }
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("播放队列").font(.title3.bold())
        Spacer()
        MoreActions("队列操作") {
          Button("查看完整队列") {
            lib.queuePanel = false
            lib.go(.queue)
          }
          Divider()
          Button("存为歌单…") { lib.beginPlaylist(player.queue) }.disabled(player.queue.isEmpty)
          Divider()
          Button("仅保留当前歌曲") { player.onlyCurrent() }.disabled(player.queue.count < 2)
          Button("恢复上一个队列") { player.restorePrevious() }.disabled(player.previousQueue == nil)
        }
        Glyph("xmark", "收起队列", 12) { lib.toggleQueue() }
      }
      if let song = player.current {
        VStack(alignment: .leading, spacing: 4) {
          Button {
            lib.listening.toggle()
          } label: {
            item(song)
          }.buttonStyle(.plain)
            .controlHint(lib.listening ? "收起正在播放" : "展开正在播放与歌词")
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
            if slots.isEmpty {
              Text("播放后可在这里查看最近的歌曲。").foregroundStyle(.secondary)
                .multilineTextAlignment(.center).padding(.top, 28)
            }
            ForEach(slots, id: \.self) { i in
              let song = tracks[i]
              selectable(song, i)
                .contextMenu {
                  Button("播放") { player.play([song]) }
                  Button("下一首播放") { player.enqueue(song) }
                  Button("加入队尾") { player.append([song]) }
                  Divider()
                  Button(lib.liked(song) ? "取消喜欢" : "喜欢") { lib.like(song) }
                }
            }
          } else {
            if slots.isEmpty {
              Text(player.stopAfterTrack ? "播完这首停止" : player.loop == .one ? "单曲循环" : "把歌曲拖到这里")
                .foregroundStyle(.secondary).padding(.top, 28)
            }
            ForEach(slots, id: \.self) { i in
              if player.queue.indices.contains(i) {
                let song = player.queue[i]
                selectable(song, i)
                  .contextMenu {
                    Button("播放") {
                      if player.queue.indices.contains(i), player.queue[i].id == song.id {
                        player.select(i)
                      }
                    }
                    if !player.priority.contains(i) {
                      Button("优先播放") {
                        if player.queue.indices.contains(i), player.queue[i].id == song.id {
                          player.prioritize(i)
                        }
                      }
                    }
                    Divider()
                    Button(lib.liked(song) ? "取消喜欢" : "喜欢") { lib.like(song) }
                    Divider()
                    Button("从队列移除") {
                      if player.queue.indices.contains(i), player.queue[i].id == song.id {
                        player.remove(at: i)
                      }
                    }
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
                      player.insert(lib.dragged, before: i, fromDownloads: lib.draggedFromDownloads)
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
                    player.insert(
                      lib.dragged, before: last, after: true,
                      fromDownloads: lib.draggedFromDownloads)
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
        }.scrollTargetLayout()
      }.focusable().focusEffectDisabled().focused($focused)
        .onAppear {
          if let offset = lib.queueOffset {
            lib.queueOffset = nil
            history = offset.history
            anchor = offset.anchor
          }
        }
        .onDisappear {
          if player.mainWindowClosed { lib.queueOffset = (history, anchor) }
        }
        .scrollPosition(id: $anchor)
        .onChange(of: history) {
          selection = nil
          hovered = nil
          if let anchor, !rows.contains(anchor) { self.anchor = nil }
        }
        .onChange(of: rows) {
          if let selection, !rows.contains(selection) { self.selection = nil }
        }
        .onKeyPress(keys: [.upArrow, .downArrow, .return]) { key in
          guard !rows.isEmpty else { return .ignored }
          let current = selection.flatMap { rows.firstIndex(of: $0) }
          if key.key == .return {
            guard let current else { return .ignored }
            play(rows[current])
          } else {
            let index =
              current.map { min(rows.count - 1, max(0, $0 + (key.key == .upArrow ? -1 : 1))) } ?? 0
            selection = rows[index]
            anchor = rows[index]
          }
          return .handled
        }
    }.padding(16).frame(width: 268).background(.background)
      .dropDestination(for: String.self) { keys, _ in
        guard keys.first == lib.dragKey else { return false }
        player.queueSelection(lib.dragged, next: false, fromDownloads: lib.draggedFromDownloads)
        return true
      }
  }
  func item(_ song: Song) -> some View {
    HStack(spacing: 10) {
      Cover(song.art, 6, seed: song.coverSeed).frame(width: 38, height: 38)
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          Text(song.name).fontWeight(.medium)
          TrackDownloadBadge(store: lib.downloads, song: song)
        }
        Text(song.artist).font(.callout).foregroundStyle(.secondary)
      }.frame(maxWidth: .infinity, alignment: .leading)
      Text(song.live ? "直播" : clock(song.duration)).font(.caption).monospacedDigit()
        .foregroundStyle(.secondary)
    }.lineLimit(1).padding(.vertical, 3).contentShape(Rectangle())
  }
}
