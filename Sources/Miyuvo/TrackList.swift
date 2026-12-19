import SwiftUI

// Keep indices relative to the complete, sorted result so playback can cross page boundaries.
struct TrackPages {
  static let size = 50
  let count: Int
  let total: Int
  let index: Int

  init(count: Int, requested: Int, enabled: Bool = true) {
    self.count = count
    total = enabled && count > 0 ? Self.page(containing: count - 1) + 1 : 1
    index = min(max(0, requested), total - 1)
  }

  static func page(containing row: Int) -> Int { row / size }

  func range(on page: Int) -> Range<Int> {
    guard total > 1 else { return 0..<count }
    let first = page * Self.size
    return first..<min(first + Self.size, count)
  }

  var visible: Range<Int> { range(on: index) }

  var groups: [Range<Int>] {
    let limit = 20
    return stride(from: 0, to: total, by: limit).map { $0..<min($0 + limit, total) }
  }
}

struct TrackPager: View {
  let pages: TrackPages
  let select: (Int) -> Void

  private func choices(_ group: Range<Int>) -> some View {
    ForEach(group, id: \.self) { page in
      let rows = pages.range(on: page)
      let span =
        rows.count == 1 ? "\(rows.upperBound)" : "\(rows.lowerBound + 1)–\(rows.upperBound)"
      Button {
        select(page)
      } label: {
        let title = "第 \(page + 1) 页　·　第 \(span) 首"
        if page == pages.index {
          Label(title, systemImage: "checkmark")
        } else {
          Text(title)
        }
      }
    }
  }

  var body: some View {
    HStack(spacing: 3) {
      Glyph("chevron.left", "上一页", 11) { select(pages.index - 1) }
        .disabled(pages.index == 0)
      Menu {
        let groups = pages.groups
        ForEach(groups, id: \.lowerBound) { group in
          if groups.count == 1 || group.count == 1 {
            choices(group)
          } else {
            Menu("第 \(group.lowerBound + 1)–\(group.upperBound) 页") {
              choices(group)
            }
          }
        }
      } label: {
        Text("\(pages.index + 1) / \(pages.total) 页").monospacedDigit()
      }
      .menuStyle(.borderlessButton).tint(.primary).fixedSize()
      .controlHint("跳转到指定页，当前第 \(pages.index + 1) 页，共 \(pages.total) 页")
      Glyph("chevron.right", "下一页", 11) { select(pages.index + 1) }
        .disabled(pages.index + 1 == pages.total)
    }.font(.system(size: 12)).fixedSize().padding(.horizontal, 2)
      .background(.primary.opacity(0.045), in: Capsule())
  }
}

enum TrackField: String, CaseIterable {
  case original = "原始顺序"
  case title = "歌曲"
  case artist = "艺人"
  case album = "专辑"
  case plays = "播放次数"
  case duration = "时长"
  case liked = "喜欢"
}

enum TrackFilter: String {
  case all = "所有歌曲"
  case liked = "仅喜欢"
  case downloaded = "仅已下载"
  case cached = "仅 LX 缓存"
}

struct TrackOrder: Equatable {
  var field = TrackField.original
  var descending = false

  mutating func choose(_ key: TrackField) {
    descending =
      key == .original ? false : key == field ? !descending : key == .plays || key == .liked
    field = key
  }

  func rows(
    _ input: [Song], term: String, filter: TrackFilter, data: CollectionData,
    cached: Set<String>, downloaded: Set<String>
  ) -> [Song] {
    let likes = field == .liked || filter == .liked ? Set(data.likes.map(\.id)) : []
    let query = term.trimmingCharacters(in: .whitespacesAndNewlines)
    let matches =
      filter == .all && query.isEmpty
      ? input
      : input.filter { song in
        switch filter {
        case .liked where !likes.contains(song.id): return false
        case .cached where !cached.contains(song.id): return false
        case .downloaded where !downloaded.contains(song.id): return false
        default: break
        }
        return query.isEmpty
          || [song.name, song.artist, song.album].contains {
            $0.localizedCaseInsensitiveContains(query)
          }
      }
    guard field != .original else { return matches }
    return matches.sorted { first, second in
      let (a, b) = descending ? (second, first) : (first, second)
      switch field {
      case .original: return false
      case .title: return a.name.localizedStandardCompare(b.name) == .orderedAscending
      case .artist: return a.artist.localizedStandardCompare(b.artist) == .orderedAscending
      case .album: return a.album.localizedStandardCompare(b.album) == .orderedAscending
      case .plays: return data.plays(a) < data.plays(b)
      case .duration: return a.duration < b.duration
      case .liked: return !likes.contains(a.id) && likes.contains(b.id)
      }
    }
  }

  // Collect file attributes once off the main thread, not on each search keystroke.
  static func localSizes(_ files: [URL]) async -> [URL: Int64] {
    var sizes: [URL: Int64] = [:]
    for file in files where file.isFileURL {
      if Task.isCancelled { break }
      if let bytes = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize {
        sizes[file] = Int64(bytes)
      }
    }
    return sizes
  }

  static func summary(_ tracks: [Song], total: Int, bytes: Int64? = nil) -> String {
    var parts = [total > tracks.count ? "\(tracks.count) / \(total) 首" : "\(tracks.count) 首"]
    let seconds = tracks.reduce(0.0) {
      $0 + ($1.live || !$1.duration.isFinite ? 0 : min(1e9, max(0, $1.duration)))
    }
    if seconds > 0 {
      let t = Int(min(seconds, 1e12))
      let duration =
        t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, (t / 60) % 60, t % 60) : clock(seconds)
      parts.append(duration)
    }
    if let bytes, bytes > 0 {
      parts.append(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
    }
    return parts.joined(separator: "  ·  ")
  }
}

// Header and rows share the same fixed trailing columns. Artist folds under
// the song name when there isn't room for a dedicated column.
struct TrackColumns {
  let width: CGFloat
  var album: Bool
  var plays: Bool
  var cover: Bool
  var artist: Bool { width >= 830 }
  var artistWidth: CGFloat { min(220, width * 0.175) }
  var albumWidth: CGFloat { max(120, min(250, width * 0.19)) }
  var rowHeight: CGFloat { cover || !artist ? 54 : 36 }
  static let playsWidth: CGFloat = 72
  static let timeWidth: CGFloat = 48
}

struct TrackColumnHeader: View {
  let columns: TrackColumns
  @Binding var order: TrackOrder
  var body: some View {
    HStack(spacing: 12) {
      column(.original, width: 24, alignment: .center)
      HStack(spacing: 13) {
        column(.title)
        if columns.artist { column(.artist, width: columns.artistWidth) }
        if columns.album { column(.album, width: columns.albumWidth) }
        if columns.plays { column(.plays, width: TrackColumns.playsWidth, alignment: .trailing) }
      }
      column(.liked, width: 28, alignment: .center)
      column(.duration, width: TrackColumns.timeWidth, alignment: .trailing)
      Color.clear.frame(width: 24)
    }.font(.system(size: 12, weight: .medium)).lineLimit(1).frame(height: 30).padding(
      .horizontal, 7
    )
    .overlay(alignment: .bottom) { Divider().opacity(0.55) }.padding(.bottom, 4)
  }
  private func column(_ key: TrackField, width: CGFloat? = nil, alignment: Alignment = .leading)
    -> some View
  {
    let current = order.field == key && key != .original
    return Button {
      order.choose(key)
    } label: {
      HStack(spacing: 3) {
        if key == .liked {
          Image(systemName: "heart").font(.system(size: 11))
        } else {
          Text(key == .original ? "#" : key.rawValue)
        }
        if current {
          Image(systemName: order.descending ? "chevron.down" : "chevron.up")
            .font(.system(size: 8, weight: .bold))
        }
      }.foregroundStyle(current ? Color.primary : Color.secondary)
        .frame(minWidth: width, maxWidth: width ?? .infinity, alignment: alignment)
        .frame(height: 30).contentShape(Rectangle())
    }.buttonStyle(.plain)
      .controlHint(
        key == .original
          ? "恢复原始顺序"
          : "按\(key.rawValue)排序" + (current ? (order.descending ? " · 当前降序" : " · 当前升序") : ""))
  }
}

struct TrackOptionsMenu: View {
  @Environment(\.activeAccent) private var accent
  @Binding var scope: TrackFilter
  @Binding var order: TrackOrder
  @Binding var album: Bool
  @Binding var plays: Bool
  @Binding var cover: Bool
  let page: Page
  let hasCache: Bool
  let source: String?
  let chooseSource: () -> Void

  var body: some View {
    let customized = scope != .all || order.field != .original
    let color = customized ? accent : Color.primary
    Menu {
      filter(.all)
      if page != .likes { filter(.liked) }
      if page != .downloads { filter(.downloaded) }
      if hasCache || scope == .cached { filter(.cached) }
      Divider()
      Menu("排序选项") {
        ForEach(TrackField.allCases, id: \.self) { field in
          Button {
            if order.field != field { order.choose(field) }
          } label: {
            option(field.rawValue, selected: order.field == field)
          }
        }
        if order.field != .original {
          Divider()
          Button {
            order.descending = false
          } label: {
            option("升序", selected: !order.descending)
          }
          Button {
            order.descending = true
          } label: {
            option("降序", selected: order.descending)
          }
        }
      }
      Menu("显示选项") {
        Toggle("专辑封面", isOn: $cover)
        Toggle("专辑名称", isOn: $album)
        Toggle("播放次数", isOn: $plays)
      }
      if let source {
        Divider()
        Button(source, action: chooseSource)
      }
    } label: {
      Image(systemName: "line.3.horizontal.decrease").font(.system(size: 14, weight: .medium))
        .frame(width: 30, height: 30)
    }.menuStyle(.borderlessButton).menuIndicator(.hidden)
      .frame(width: 30, height: 30)
      .background(color.opacity(customized ? 0.105 : 0.055), in: Circle())
      .tint(color)
      .controlHint("筛选、排序与显示选项 · " + scope.rawValue + " · " + order.field.rawValue)
  }

  private func filter(_ value: TrackFilter) -> some View {
    Button {
      scope = value
    } label: {
      option(value.rawValue, selected: scope == value)
    }
  }
  @ViewBuilder private func option(_ text: String, selected: Bool) -> some View {
    if selected { Label(text, systemImage: "checkmark") } else { Text(text) }
  }
}
