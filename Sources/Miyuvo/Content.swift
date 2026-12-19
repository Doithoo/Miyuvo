import SwiftUI

struct Content: View {
  @Environment(Library.self) private var lib
  @Environment(Player.self) private var player
  let page: Page
  let inset: CGFloat
  let filterFocus: FocusState<Bool>.Binding
  @State private var fetched = [Song]()
  @State private var loading = true
  @State private var error: String?
  @State private var retry = 0
  @AppStorage("showAlbums") private var showAlbums = false
  @State private var selectedAlbum: String?
  @State private var anchor: Int?
  @AppStorage("rememberScroll") private var rememberScroll = true
  @State private var filter = ""
  @State private var confirmingClear = false
  @State private var cached = Set<String>()
  @State private var onlyCached = false
  @State private var locateCurrent = false

  @State private var highlighted: TrackSelection?
  @State private var editing = false
  @State private var selected = Set<String>()
  @State private var dropID: String?
  @State private var dragPrefix = UUID().uuidString
  private var playlist: Playlist? {
    guard case .list(let id) = page else { return nil }
    return lib.data.lists.first { $0.id == id }
  }
  var pageTitle: String? {
    if case .shelf = page { return nil }
    if case .list(let id) = page { return lib.data.lists.first { $0.id == id }?.name ?? page.title }
    return page.title
  }
  private var emptyLibrary: (symbol: String, title: String, hint: String)? {
    switch page {
    case .downloads
    where lib.downloads.records.isEmpty && lib.downloads.jobs.isEmpty && lib.downloads.issue == nil:
      return ("arrow.down.circle", "还没有已下载的音乐", "在歌曲菜单中选择「下载到本机」，离线时也能收听。")
    case .local where lib.data.local.isEmpty:
      return ("music.note.house", "还没有本地音乐", "将音频文件或文件夹拖到这里，或按 ⌘O 导入。")
    case .likes where lib.data.likes.isEmpty:
      return ("heart", "还没有喜欢的歌曲", "点歌曲旁的爱心，把喜欢的音乐留在这里。")
    case .recent where lib.data.recent.isEmpty:
      return ("clock", "还没有播放记录", "听过的歌曲和电台会出现在这里。")
    default: return nil
    }
  }
  var songs: [Song] {
    switch page {
    case .downloads: return lib.downloads.saved
    case .likes: return lib.data.likes
    case .recent: return lib.data.recent
    case .local:
      guard showAlbums, let selectedAlbum else { return lib.data.local }
      return lib.data.local.filter { $0.album == selectedAlbum }
    case .list:
      return playlist.map { lib.data.tracks(in: $0, downloads: lib.downloads.saved) } ?? []
    case .radio: return Catalog.stations
    case .queue: return player.queue
    case .search(let term, .library):
      var data = lib.data
      data.local += lib.downloads.saved
      return data.search(term)
    default: return fetched
    }
  }
  func fetch() async {
    loading = true
    error = nil
    defer { loading = false }
    do {
      switch page {
      case .shelf(let item):
        if retry == 0, let available = lib.discovery.previews[item.id], !available.isEmpty {
          fetched = available
        } else {
          let result = try await Catalog.tracks(item)
          try Task.checkCancellation()
          fetched = result
          lib.discovery.updatePreview(item, songs: result)
        }
      case .mix(let mix): fetched = try await Catalog.audius(mix: mix)
      case .search(let term, let provider): fetched = try await Catalog.search(term, in: provider)
      default: break
      }
    } catch {
      if !Task.isCancelled { self.error = error.localizedDescription }
    }
  }
  var body: some View {
    if page == .queue {
      ScrollViewReader { proxy in
        content.onChange(of: locateCurrent) { _, _ in
          withAnimation { proxy.scrollTo(player.index, anchor: .center) }
        }
      }
    } else {
      content
    }
  }
  private var content: some View {
    let term = filter.trimmingCharacters(in: .whitespacesAndNewlines)
    let selection = onlyCached && lib.useLXCache ? songs.filter { cached.contains($0.id) } : songs
    let tracks =
      term.isEmpty
      ? selection
      : selection.filter { song in
        [song.name, song.album, song.artist].contains { $0.localizedCaseInsensitiveContains(term) }
      }
    return ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        if let pageTitle {
          HStack {
            Text(pageTitle).font(.system(size: 23, weight: .bold)).lineLimit(1).hoverHint(pageTitle)
            Spacer()
            if page == .downloads {
              Button("打开文件夹") { lib.downloads.openFolder() }.buttonStyle(ListActionStyle())
            }
          }.padding(.bottom, 16)
          if editing, let list = playlist {
            BatchBar(list: list, tracks: tracks, ids: $selected) {
              selected = []
              editing = false
            }
          }
        }
        if page == .downloads { DownloadQueueView(store: lib.downloads) }
        if emptyLibrary == nil && !editing && (page != .downloads || !songs.isEmpty) {
          listHeader(tracks)
        }
        if page == .local && showAlbums && selectedAlbum == nil && !tracks.isEmpty {
          Albums(songs: tracks, selection: $selectedAlbum)
        } else if !tracks.isEmpty {
          LazyVStack(spacing: 0) {
            ForEach(tracks.indices, id: \.self) { i in
              if let list = playlist, editing {
                editable(tracks[i], i, list)
              } else {
                SongRow(
                  song: tracks[i], position: i, cached: cached.contains(tracks[i].id),
                  highlighted: $highlighted
                ) {
                  if page == .queue {
                    player.select(i)
                  } else if page == .downloads {
                    let playable = tracks.filter { lib.downloads.file($0) != nil }
                    if let index = playable.firstIndex(where: { $0.id == tracks[i].id }) {
                      player.play(playable, at: index)
                    } else {
                      lib.notice = "下载文件已移动或删除。请从歌曲菜单重新下载。"
                    }
                  } else {
                    player.play(tracks, at: i)
                  }
                }
              }
            }
          }.scrollTargetLayout()
        } else if loading || lib.importing {
          ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(45)
        } else if let error {
          VStack(spacing: 12) {
            Text(error).foregroundStyle(.secondary)
            Button("重试") { retry += 1 }
          }.frame(maxWidth: .infinity).padding(.vertical, 30)
        } else if !term.isEmpty {
          ContentUnavailableView("没有匹配的歌曲", systemImage: "magnifyingglass")
        } else if emptyLibrary == nil && page != .downloads {
          empty
        }
      }.padding(.horizontal, inset).padding(.top, 18).padding(.bottom, Layout.endSpace).frame(
        maxWidth: .infinity, alignment: .leading)
    }.scrollPosition(id: $anchor, anchor: .top)
      .onAppear {
        if rememberScroll, let previous = lib.positions[page], case .list = page {
          filter = previous.filter
          onlyCached = previous.cached
          if let id = previous.id {
            let term = previous.filter.trimmingCharacters(in: .whitespacesAndNewlines)
            let rows = songs.filter { song in
              term.isEmpty
                || [song.name, song.artist, song.album].contains {
                  $0.localizedCaseInsensitiveContains(term)
                }
            }
            anchor = rows.firstIndex { $0.id == id }
          }
        }
      }.onDisappear {
        if case .list = page {
          lib.positions[page] =
            rememberScroll
            ? ListPosition(
              id: anchor.flatMap { tracks.indices.contains($0) ? tracks[$0].id : nil },
              filter: filter, cached: onlyCached) : nil
        }
      }.overlay {
        if let emptyLibrary, !lib.importing, !loading, error == nil, term.isEmpty {
          VStack(spacing: 10) {
            Image(systemName: emptyLibrary.symbol).font(.system(size: 42, weight: .light))
              .foregroundStyle(.tertiary).padding(.bottom, 4)
            Text(emptyLibrary.title).font(.system(size: 17, weight: .semibold))
            Text(emptyLibrary.hint)
              .foregroundStyle(.secondary)
          }.padding(.bottom, Layout.indicatorBottom).allowsHitTesting(false)
        }
      }.onChange(of: filter) {
        highlighted = nil
        selected = []
      }
      .onChange(of: onlyCached) {
        highlighted = nil
        selected = []
      }
      .onChange(of: selectedAlbum) { highlighted = nil }
      #if DEBUG
        .onAppear {
          if ProcessInfo.processInfo.environment["MIYUVO_SNAPSHOT"] != nil,
            ProcessInfo.processInfo.environment["MIYUVO_PAGE"] == "playlist"
          {
            editing = true
            selected = ["mist", "pool"]
          }
        }
      #endif
      .task(id: retry) { await fetch() }
      .onChange(of: AppNetwork.shared.route) { _, _ in retry += 1 }
      .task(id: lib.useLXCache) {
        guard lib.useLXCache, case .list = page else {
          onlyCached = false
          cached = []
          return
        }
        #if DEBUG
          let env = ProcessInfo.processInfo.environment
          if env["MIYUVO_SNAPSHOT"] != nil, env["MIYUVO_PAGE"] == "tracks" {
            cached = ["mist", "pool"]
            highlighted = TrackSelection(id: "jazz", position: 1)
            return
          }
        #endif
        let ids = await LXMedia.cachedIDs(songs)
        if !Task.isCancelled { cached = ids }
      }
  }

  @ViewBuilder private func editable(_ song: Song, _ index: Int, _ list: Playlist) -> some View {
    let movable = list.rule == nil && filter.isEmpty && !onlyCached
    let checked = selected.contains(song.id)
    let row = HStack(spacing: 12) {
      Button {
        if checked { selected.remove(song.id) } else { selected.insert(song.id) }
      } label: {
        HStack(spacing: 13) {
          Image(systemName: checked ? "checkmark.circle.fill" : "circle").font(.title3)
            .foregroundStyle(checked ? Color.miyuvo : Color.secondary).frame(width: 24)
          Cover(song.art, 6).frame(width: 42, height: 42)
          VStack(alignment: .leading, spacing: 3) {
            Text(song.name).font(.system(size: 14, weight: .medium))
            Text(song.artist).font(.system(size: 12)).foregroundStyle(.secondary)
          }.frame(maxWidth: .infinity, alignment: .leading)
          Text(song.album).foregroundStyle(.secondary).frame(width: 146, alignment: .leading)
          Text(song.live ? "直播" : clock(song.duration)).monospacedDigit().foregroundStyle(
            .secondary)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).hoverHint((checked ? "取消选择 " : "选择 ") + song.name)
      if movable {
        Image(systemName: "line.3.horizontal").frame(width: 28, height: 38).foregroundStyle(
          .secondary
        )
        .contentShape(Rectangle()).draggable(dragPrefix + song.id) {
          Text(song.name).padding(9).background(.regularMaterial, in: Capsule())
        }
        .hoverHint("拖动排序，已选歌曲一起移动")
      }
    }.lineLimit(1).padding(.horizontal, 7).frame(height: 56)
      .background(
        Color.miyuvo.opacity(dropID == song.id ? 0.17 : checked ? 0.07 : 0),
        in: RoundedRectangle(cornerRadius: 8))
    if movable {
      row.dropDestination(for: String.self) { items, point in
        guard let item = items.first, item.hasPrefix(dragPrefix) else { return false }
        let source = String(item.dropFirst(dragPrefix.count))
        let ids: Set<String> = selected.contains(source) ? selected : [source]
        withAnimation { lib.data.move(ids, in: list.id, to: song.id, after: point.y > 28) }
        return true
      } isTargeted: {
        if $0 { dropID = song.id } else if dropID == song.id { dropID = nil }
      }
    } else {
      row
    }
  }
  @ViewBuilder func listHeader(_ tracks: [Song]) -> some View {
    if case .search(let term, let selected) = page {
      HStack(spacing: 6) {
        ForEach(Provider.allCases) { provider in
          Button {
            lib.provider = provider
            lib.query = term
            lib.go(.search(term, provider))
          } label: {
            Text(provider.rawValue).fontWeight(selected == provider ? .semibold : .regular)
              .padding(.horizontal, 15).padding(.vertical, 7)
              .background(
                selected == provider ? Color.primary.opacity(0.09) : .clear, in: Capsule())
          }.buttonStyle(.plain)
        }
        Spacer()
        Text("“\(term)”").foregroundStyle(.secondary).lineLimit(1)
      }.padding(.bottom, 14)
    }
    if case .shelf(let item) = page {
      VStack(alignment: .leading, spacing: 15) {
        HStack(spacing: 21) {
          Cover(item.art, 15).frame(width: 145, height: 145).shadow(
            color: .black.opacity(0.1), radius: 6, y: 4)
          VStack(alignment: .leading, spacing: 9) {
            Text(item.title).font(.system(size: 23, weight: .bold)).lineLimit(2)
            Text(
              item.source.rawValue
                + (item.subtitle == item.source.rawValue ? "" : "  ·  " + item.subtitle)
            )
            .lineLimit(1).foregroundStyle(.secondary)
            if !fetched.isEmpty {
              HStack(spacing: 10) {
                playAll(tracks)
                let saved = lib.data.lists.contains { $0.id == item.id }
                Button {
                  lib.saveShelf(item, songs: fetched)
                } label: {
                  Label(saved ? "查看收藏" : "收藏歌单", systemImage: saved ? "checkmark" : "plus")
                }.buttonStyle(ListActionStyle()).hoverHint(saved ? "查看已收藏的歌单" : "将当前歌单保存到我的歌单")
                Menu {
                  Button("加入队尾") { player.append(tracks) }
                  Button("下载…") { lib.downloads.ask(tracks, group: item.title) }
                  Button("刷新曲目") {
                    fetched = []
                    retry += 1
                  }
                } label: {
                  Image(systemName: "ellipsis")
                }.fixedSize().controlHint("歌单操作")
              }
            }
          }
          Spacer(minLength: 0)
        }
        if !fetched.isEmpty {
          HStack {
            Text(
              item.count > fetched.count
                ? "可见 \(fetched.count) / \(item.count) 首" : "\(fetched.count) 首"
            ).foregroundStyle(.secondary)
            if item.source == .wy { sourceButton }
            Spacer()
            filterField
          }
        }
      }.padding(.bottom, 16)
    } else if case .mix(let mix) = page {
      HStack(spacing: 20) {
        Cover(mix.id, 13).frame(width: 134, height: 134)
        VStack(alignment: .leading, spacing: 9) {
          Text(mix.label).font(.system(size: 19, weight: .semibold))
          Text("Audius  ·  \(tracks.count) 首").foregroundStyle(.secondary)
          playAll(tracks)
        }
      }.padding(.bottom, 21)
    } else {
      HStack {
        if page == .queue && !tracks.isEmpty {
          QueuePlayButton()
          Button {
            locateCurrent.toggle()
          } label: {
            Label("第 \(player.index + 1) / \(tracks.count) 首", systemImage: "scope")
              .monospacedDigit().foregroundStyle(.secondary)
          }.buttonStyle(.plain).hoverHint("定位当前曲目")
        } else if !tracks.isEmpty {
          playAll(tracks)
        }
        if page == .radio {
          Text("SomaFM   ·   直播").foregroundStyle(.secondary)
        } else if page != .queue && !tracks.isEmpty {
          Text("\(tracks.count) 首").foregroundStyle(.secondary)
        }
        if page == .downloads { Text("·  " + lib.downloads.size).foregroundStyle(.secondary) }
        Spacer()
        if page == .downloads { filterField }
        if case .list = page {
          if !cached.isEmpty {
            Button {
              onlyCached.toggle()
            } label: {
              Label("已有缓存", systemImage: onlyCached ? "checkmark.circle.fill" : "checkmark.circle")
            }.buttonStyle(ListActionStyle(active: onlyCached))
              .accessibilityAddTraits(onlyCached ? .isSelected : [])
              .hoverHint(onlyCached ? "显示全部歌曲" : "只看在 LX 找到本机音频的曲目，播放时会检查完整性")
          }
          filterField
        }
        if page == .queue && !tracks.isEmpty {
          Button("存为歌单…") { lib.beginPlaylist(tracks) }.buttonStyle(ListActionStyle())
            .hoverHint("按列表顺序新建歌单，重复歌曲只保留第一次出现的位置")
        }
        if (page == .queue || page == .recent) && !tracks.isEmpty {
          Button(page == .queue ? "清空队列…" : "清空记录…") { confirmingClear = true }
            .buttonStyle(ListActionStyle())
            .alert(page == .queue ? "停止播放并清空队列？" : "清空最近播放记录？", isPresented: $confirmingClear) {
              Button("取消", role: .cancel) {}
              Button("清空", role: .destructive) {
                if page == .queue { player.clearQueue() } else { lib.data.recent = [] }
              }
            }
        }
        if page == .local {
          if showAlbums, let selectedAlbum {
            Button("‹ 全部专辑") { self.selectedAlbum = nil }
            Text(selectedAlbum).lineLimit(1).fontWeight(.medium)
          } else {
            Picker("", selection: $showAlbums) {
              Text("歌曲").tag(false)
              Text("专辑").tag(true)
            }.labelsHidden().pickerStyle(.segmented).frame(width: 120)
          }
        }
        if page != .downloads && (tracks.contains(where: \.needsSource) || isMetadataSearch) {
          sourceButton
        }
        if let list = playlist {
          if list.rule != nil {
            Glyph("slider.horizontal.3", "编辑智能歌单规则", 14) { lib.ruleDraft = list }
          }
          Button {
            selected = highlighted?.matchingID(in: tracks).map { [$0] } ?? []
            highlighted = nil
            editing = true
          } label: {
            Label("选择", systemImage: "checklist")
          }.buttonStyle(ListActionStyle()).disabled(tracks.isEmpty).hoverHint("选择歌曲以批量下载或整理")
        }
      }.lineLimit(1).padding(.bottom, 16)
    }
  }
  private var sourceButton: some View {
    let name = lib.active?.name ?? "选择音源"
    return Button {
      lib.showSources = true
    } label: {
      Text(name).lineLimit(1).truncationMode(.tail)
    }.buttonStyle(ListActionStyle()).frame(maxWidth: 110, alignment: .trailing)
      .fixedSize(horizontal: true, vertical: true).hoverHint("切换音源 · " + name)
  }
  var filterField: some View {
    HStack(spacing: 6) {
      Image(systemName: "line.3.horizontal.decrease").foregroundStyle(.secondary)
      TextField(page == .downloads ? "筛选已下载" : "在歌单中筛选", text: $filter).textFieldStyle(.plain)
        .focused(filterFocus)
      if !filter.isEmpty {
        Button {
          filter = ""
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }.buttonStyle(.plain).controlHint("清除歌单筛选")
      }
    }.padding(.horizontal, 10).frame(minWidth: 115, idealWidth: 170, maxWidth: 170).frame(
      height: 29
    ).background(
      .primary.opacity(0.06), in: Capsule())
  }
  var isMetadataSearch: Bool {
    if case .search(_, let p) = page { return p == .kw || p == .wy }
    return false
  }
  func playAll(_ tracks: [Song]) -> some View {
    Button {
      let playable = page == .downloads ? tracks.filter { lib.downloads.file($0) != nil } : tracks
      if playable.isEmpty { lib.notice = "没有找到下载文件，请重新下载。" } else { player.play(playable) }
    } label: {
      Label(page == .radio ? "收听" : "播放全部", systemImage: "play.fill").padding(.horizontal, 8)
    }.buttonStyle(.borderedProminent).controlSize(.large).disabled(tracks.isEmpty)
  }
  var empty: some View {
    let hint: String
    switch page {
    case .local: hint = "这张专辑中没有歌曲。"
    case .list where playlist?.rule != nil: hint = "没有符合条件的歌曲，可编辑规则。"
    case .list: hint = "在歌曲的更多菜单中选「添加到歌单」。"
    case .queue: hint = "选择一首歌曲开始播放。"
    default: hint = "未找到歌曲，试试其他关键词或曲库。"
    }
    return ContentUnavailableView(hint, systemImage: "music.note.list")
      .frame(maxWidth: .infinity, minHeight: 265)
  }
}

private struct QueuePlayButton: View {
  @Environment(Player.self) private var player
  var body: some View {
    Button {
      player.toggle()
    } label: {
      Label(
        player.playing ? player.playAction : player.progress.elapsed > 0 ? "继续播放" : "播放",
        systemImage: player.playing ? "pause.fill" : "play.fill"
      ).padding(.horizontal, 8)
    }.buttonStyle(.borderedProminent).controlSize(.large)
  }
}

struct Albums: View {
  let songs: [Song]
  @Binding var selection: String?
  var body: some View {
    let albums = Dictionary(grouping: songs, by: \.album)
    return LazyVGrid(
      columns: [GridItem(.adaptive(minimum: 134, maximum: 195), spacing: 17)], alignment: .leading,
      spacing: 22
    ) {
      ForEach(
        albums.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self
      ) { name in
        if let tracks = albums[name], let first = tracks.first {
          Button {
            selection = name
          } label: {
            VStack(alignment: .leading, spacing: 5) {
              Cover(first.art, 11).aspectRatio(1, contentMode: .fit).padding(.bottom, 4)
              Text(name).font(.system(size: 14, weight: .semibold))
              Text("\(tracks.count) 首 · \(first.artist)").font(.caption).foregroundStyle(.secondary)
            }.lineLimit(1).contentShape(Rectangle())
          }.buttonStyle(ArtworkButton())
        }
      }
    }
  }
}

struct ArtworkButton: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1).animation(
      .easeOut(duration: 0.14), value: configuration.isPressed)
  }
}

private struct ListActionStyle: ButtonStyle {
  var active = false
  func makeBody(configuration: Configuration) -> some View {
    LabelView(configuration: configuration, active: active)
  }
  private struct LabelView: View {
    let configuration: ButtonStyleConfiguration
    let active: Bool
    @State private var hover = false
    var body: some View {
      configuration.label.font(.system(size: 13, weight: .medium))
        .foregroundStyle(
          active ? Color.miyuvo : hover ? Color.primary : Color(nsColor: .secondaryLabelColor)
        )
        .padding(.horizontal, 9).frame(height: 29)
        .background(
          (active ? Color.miyuvo : Color.primary).opacity(
            configuration.isPressed ? 0.14 : active ? 0.10 : hover ? 0.07 : 0), in: Capsule()
        )
        .contentShape(Capsule()).onHover { hover = $0 }
    }
  }
}

// Position distinguishes duplicate tracks in the queue. The ID guards against a replaced row.
struct TrackSelection: Equatable {
  let id: String
  let position: Int

  func matchingID(in songs: [Song]) -> String? {
    songs.indices.contains(position) && songs[position].id == id ? id : nil
  }
}

extension View {
  func trackGestures(selected: Bool, select: @escaping () -> Void, play: @escaping () -> Void)
    -> some View
  {
    contentShape(Rectangle())
      .onTapGesture(count: 2, perform: play)
      .simultaneousGesture(TapGesture().onEnded { select() })
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
      .accessibilityAction { play() }
      .accessibilityAction(named: "选择") { select() }
  }
}

struct SongRow: View {
  @Environment(Library.self) private var lib
  @Environment(Player.self) private var player
  let song: Song
  let position: Int
  let cached: Bool
  @Binding var highlighted: TrackSelection?
  var selection: TrackSelection { TrackSelection(id: song.id, position: position) }
  var selected: Bool { highlighted == selection }
  func select() { highlighted = selection }
  func play() {
    select()
    if lib.page == .queue && active && (player.playing || player.waiting) { return }
    action()
  }
  let action: () -> Void
  @State private var hover = false
  var rowAction: String { active && lib.page == .queue ? player.playAction : "播放" }
  var active: Bool { lib.page == .queue ? player.index == position : player.current?.id == song.id }
  var body: some View {
    HStack(spacing: 12) {
      Button(action: action) {
        Group {
          if hover {
            Image(
              systemName: active && lib.page == .queue && player.playing
                ? "pause.fill" : "play.fill"
            ).foregroundStyle(active ? Color.miyuvo : Color.primary)
          } else if active {
            Image(systemName: "waveform").foregroundStyle(Color.miyuvo)
          } else {
            Text(String(format: "%02d", position + 1)).monospacedDigit().foregroundStyle(
              .secondary)
          }
        }.font(.system(size: 12)).frame(width: 24, height: 36).contentShape(Rectangle())
      }.buttonStyle(.plain).controlHint(rowAction + " " + song.name)
      HStack(spacing: 13) {
        Cover(song.art, 6).frame(width: 42, height: 42)
        VStack(alignment: .leading, spacing: 3) {
          Text(song.name).font(.system(size: 14, weight: .medium)).foregroundStyle(
            active ? Color.miyuvo : Color.primary)
          Text(song.artist).font(.system(size: 12)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
        if lib.page == .queue, let rank = player.priority.firstIndex(of: position) {
          Text(rank == 0 ? "下一首" : "待播 \(rank + 1)").font(.caption)
            .foregroundStyle(.secondary).padding(.horizontal, 7).padding(.vertical, 3)
            .background(.primary.opacity(0.05), in: Capsule())
        }
        if let item = lib.downloads.record(song.id) {
          Image(
            systemName: item.available ? "arrow.down.circle.fill" : "exclamationmark.triangle"
          ).font(.caption).foregroundStyle(.secondary).hoverHint(
            item.available ? "已下载，可离线播放" : "文件已移动，请重新下载")
        } else if lib.downloads.jobs.contains(where: { $0.id == song.id }) {
          Image(systemName: "arrow.down.circle.dotted").foregroundStyle(.secondary).hoverHint(
            "查看已下载中的任务")
        } else if cached {
          Image(systemName: "checkmark.circle").font(.system(size: 12)).foregroundStyle(
            .secondary
          ).hoverHint("LX 本机缓存")
        }
        Text(song.album).foregroundStyle(.secondary).frame(width: 146, alignment: .leading)
      }.frame(height: 56)
        .trackGestures(selected: selected, select: select, play: play)
      Glyph(lib.liked(song) ? "heart.fill" : "heart", lib.liked(song) ? "取消喜欢" : "喜欢", 14) {
        lib.like(song)
      }
      .foregroundStyle(lib.liked(song) ? Color.miyuvo : Color.secondary)
      Text(song.live ? "直播" : clock(song.duration)).monospacedDigit().font(.system(size: 12))
        .foregroundStyle(.secondary).frame(width: 45, height: 56)
        .trackGestures(selected: selected, select: select, play: play)
        .accessibilityHidden(true)
      Menu {
        actions
      } label: {
        Image(systemName: "ellipsis").frame(width: 24, height: 26).contentShape(Rectangle())
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .tint(hover ? Color.primary : Color.secondary).controlHint("歌曲操作")
    }.lineLimit(1).padding(.horizontal, 7).frame(height: 56)
      .background(
        selected
          ? Color.miyuvo.opacity(hover ? 0.17 : 0.12) : Color.primary.opacity(hover ? 0.055 : 0),
        in: RoundedRectangle(cornerRadius: 7)
      )
      .onHover { hover = $0 }.contextMenu { actions }
  }
  @ViewBuilder var actions: some View {
    Button(rowAction, action: action)
    if lib.page == .queue {
      if !active && !player.priority.contains(position) {
        Button("优先播放") { player.prioritize(position) }
      }
    } else {
      Button("下一首播放") { player.enqueue(song) }
    }
    Button("加入队尾") { player.append([song]) }
    if !song.artist.isEmpty && !song.live {
      Button("搜索艺人「" + song.artist + "」") {
        let catalog: Provider =
          song.local ? .library : song.source == "kw" ? .kw : song.needsSource ? .wy : .audius
        lib.go(.search(song.artist, catalog))
      }
    }
    Menu("添加到歌单") {
      Button("新建歌单…") {
        lib.beginPlaylist([song])
      }
      ForEach(lib.data.lists.filter { $0.rule == nil }) { list in
        Button(list.name) { lib.add(song, to: list) }.disabled(
          list.songs.contains { $0.id == song.id })
      }
    }
    Menu("连播时跳过") {
      Button(player.blocks.songs[song.id] == nil ? "屏蔽这首歌" : "解除歌曲屏蔽") {
        player.blocks.songs[song.id] =
          player.blocks.songs[song.id] == nil ? song.name + " · " + song.artist : nil
      }
      if !song.artist.isEmpty {
        Button(player.blocks.artists.contains(song.artist) ? "解除艺人屏蔽" : "屏蔽 " + song.artist) {
          if !player.blocks.artists.insert(song.artist).inserted {
            player.blocks.artists.remove(song.artist)
          }
        }
      }
    }
    DownloadActions(store: lib.downloads, song: song)
    if song.local, let url = song.url {
      Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
    if lib.page == .queue { Button("从队列移除") { player.remove(at: position) } }
    if lib.page == .recent { Button("从最近播放移除") { lib.data.recent.removeAll { $0.id == song.id } } }
    if case .list(let id) = lib.page,
      lib.data.lists.contains(where: { $0.id == id && $0.rule == nil })
    {
      Button("从歌单移除") {
        if let i = lib.data.lists.firstIndex(where: { $0.id == id }) {
          lib.data.lists[i].songs.removeAll { $0.id == song.id }
        }
      }
    }
    if lib.page == .local { Button("从资料库移除") { lib.data.local.removeAll { $0.id == song.id } } }
  }
}
