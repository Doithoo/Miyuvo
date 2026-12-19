import SwiftUI

extension View {
  @ViewBuilder func miyuvoGlass(_ radius: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    if #available(macOS 26.0, *) {
      self.foregroundStyle(Color(nsColor: .labelColor), Color(nsColor: .secondaryLabelColor))
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.18), in: shape)
        .glassEffect(.regular, in: shape)
    } else {
      self.background(.regularMaterial, in: shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.08)))
    }
  }
}

struct ExploreView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.activeAccent) private var accent
  @Environment(Library.self) private var lib
  @Environment(Player.self) private var player
  @AppStorage("rememberScroll") private var rememberScroll = true
  @AppStorage("homeSections") private var sections = HomePart.initial
  let page: Page
  @State private var hovering: Shelf?
  @State private var playRequest: Shelf?
  @State private var highlighted: TrackSelection?
  private var feed: Discovery { lib.discovery }
  private var home: Bool { page == .discover }
  let filterFocus: FocusState<Bool>.Binding
  var body: some View {
    @Bindable var discovery = feed
    GeometryReader { geo in
      let inset = Layout.inset(geo.size.width)
      let columns = Layout.columns(geo.size.width)
      ScrollViewReader { scroll in
        ScrollView {
          VStack(alignment: .leading, spacing: 30) {
            let offline = AppNetwork.shared.offline
            let parts: [HomePart] =
              offline
              ? [.listening, .personal] : home ? HomePart.ordered(sections) : [.lists, .charts]
            if offline {
              HStack {
                Label("离线收听", systemImage: "wifi.slash").font(Design.pageTitle)
                Spacer()
                Button("已下载") { lib.go(.downloads) }
                Button("本地音乐") { lib.go(.local) }
                Button("恢复在线") { AppNetwork.shared.offline = false }
              }.buttonStyle(ListActionStyle())
            }
            if home && !offline && parts.allSatisfy({ $0 == .listening || $0 == .personal })
              && (!parts.contains(.listening) || player.current == nil || player.canSuggestQueue)
              && (!parts.contains(.personal) || lib.collectionSongs.isEmpty)
            {
              ContentUnavailableView {
                Label("从一首歌开始", systemImage: "music.note")
              } description: {
                Text(parts.contains(.listening) ? "播放一首歌后，就可以在这里继续收听。" : "播放或添加歌曲后，这里会出现为你精选的音乐。")
              } actions: {
                Button("浏览歌单") { lib.go(.browse) }
                Button("添加本地音乐") { lib.chooseFiles() }
              }.frame(maxWidth: .infinity, minHeight: geo.size.height * 0.7)
            }
            ForEach(parts, id: \.self) { part in
              if home && (part == .listening || part == .personal) { PersonalRow(part: part) }
              if part == .charts && page != .browse {
                VStack(alignment: .leading, spacing: 13) {
                  if home
                    && HomePart.ordered(sections).first(where: { $0 == .lists || $0 == .charts })
                      == .lists
                  {
                    heading("热门榜单", .charts)
                  } else {
                    browseHeader
                  }
                  HStack(spacing: 20) {
                    ForEach(Shelf.highlights(feed.source)) { item in
                      ChartPreview(
                        shelf: item, songs: feed.previews[item.id], request: $playRequest)
                    }
                  }
                }
              }
              if part == .lists && page != .charts {
                VStack(alignment: .leading, spacing: 13) {
                  if home {
                    if HomePart.ordered(sections).first(where: { $0 == .lists || $0 == .charts })
                      == .lists
                    {
                      browseHeader
                    } else {
                      heading("热门歌单", .browse)
                    }
                  } else {
                    VStack(alignment: .leading, spacing: 9) {
                      browseHeader
                      topics(width: geo.size.width - 2 * inset)
                    }.padding(.bottom, 4)
                  }
                  if let error = feed.browsingError, feed.playlists.isEmpty {
                    problem(error)
                  } else if feed.playlists.isEmpty {
                    placeholder(columns)
                  } else {
                    let items =
                      home
                      ? Array(feed.playlists.prefix(columns))
                      : (feed.sortByPlays
                        ? feed.playlists.sorted { $0.plays > $1.plays } : feed.playlists)
                    grid(items, columns)
                    if let error = feed.browsingError { problem(error) }
                  }
                  if !home, feed.playlistPage != nil || feed.page > 0 {
                    pagination
                  }
                }
              }
              if part == .charts && page == .charts {
                VStack(alignment: .leading, spacing: 14) {
                  HStack {
                    Text("更多榜单").font(.title2.bold())
                    Spacer()
                    TextField("筛选榜单", text: $discovery.chartFilter).focused(filterFocus)
                      .textFieldStyle(.roundedBorder).frame(
                        width: 160)
                  }
                  if let error = feed.chartError {
                    problem(error)
                  } else if feed.charts.isEmpty {
                    placeholder(columns)
                  } else {
                    let items = feed.charts.filter {
                      feed.chartFilter.isEmpty
                        || $0.title.localizedCaseInsensitiveContains(feed.chartFilter)
                    }
                    if items.isEmpty {
                      ContentUnavailableView("没有符合条件的榜单", systemImage: "magnifyingglass")
                    } else {
                      grid(items, columns)
                    }
                  }
                }
              }
              if home && part == .mood {
                VStack(alignment: .leading, spacing: 12) {
                  Text("按场景听 · Audius").font(Design.sectionTitle)
                  LazyVGrid(columns: gridItems(columns), alignment: .leading, spacing: 18) {
                    ForEach(Mix.scenes) { mix in
                      Button {
                        lib.go(.mix(mix))
                      } label: {
                        CaptionedCover(
                          art: mix.id == "sleep" ? "mist" : mix.id, title: mix.name,
                          subtitle: mix.label)
                      }.buttonStyle(ArtworkButton()).hoverHint("查看 " + mix.name + " · " + mix.label)
                    }
                  }
                }
              }
            }
          }.padding(.horizontal, inset).padding(.top, Design.pageTop).padding(
            .bottom, Layout.endSpace
          )
          .background(
            BrowseOffset(
              key: rememberScroll
                ? "scroll-\(page.title)-\(feed.source.key)-\(home ? 0 : feed.topic)-\(home ? 0 : feed.page)"
                : "",
              ready: home || (page == .browse ? !feed.playlists.isEmpty : !feed.charts.isEmpty)))
        }
        .onAppear {
          if !rememberScroll { scroll.scrollTo("top", anchor: .top) }
        }
        .onChange(of: feed.playlists.map(\.id)) { _, _ in
          if !rememberScroll && !home { scroll.scrollTo("top", anchor: .top) }
        }
      }
    }
    .task(id: playRequest) {
      guard let card = playRequest else { return }
      defer { if playRequest == card { playRequest = nil } }
      do {
        let result = try await Catalog.loadShelf(card)
        guard !Task.isCancelled, feed.source == card.source, !AppNetwork.shared.offline else {
          return
        }
        if result.songs.count == result.total { feed.updatePreview(card, songs: result.songs) }
        player.play(result.songs)
      } catch { if !Task.isCancelled { lib.notice = error.localizedDescription } }
    }
    .task(id: feed.query + sections + String(AppNetwork.shared.offline)) {
      guard !AppNetwork.shared.offline else { return }
      if page == .browse {
        await feed.loadLists(home: false)
      } else {
        let parts = HomePart.ordered(sections)
        let shouldLoad = !home || parts.contains(.charts)
        async let previews: Void = shouldLoad ? feed.highlights() : ()
        if home {
          if parts.contains(.lists) { await feed.loadLists(home: true) }
        } else {
          await feed.loadCharts()
        }
        await previews
      }
    }
  }

  private var browseHeader: some View {
    @Bindable var discovery = feed
    return HStack(spacing: 12) {
      if home {
        if HomePart.ordered(sections).first(where: { $0 == .lists || $0 == .charts }) == .lists {
          heading("热门歌单", .browse)
        } else {
          heading("热门榜单", .charts)
        }
      } else {
        Text(page.title).font(Design.pageTitle)
      }
      Menu {
        Section("浏览平台") {
          ForEach(ShelfSource.allCases, id: \.self) { source in
            Button {
              lib.browseSource = source
            } label: {
              if source == feed.source {
                Label(source.rawValue, systemImage: "checkmark")
              } else {
                Text(source.rawValue)
              }
            }
          }
        }
        if feed.source != .audius {
          Divider()
          Button(lib.active == nil ? "选择播放音源…" : "切换播放音源…") { lib.showSources = true }
        }
      } label: {
        Text(feed.source.rawValue)
      }.menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize().tint(.primary)
        .font(.system(size: 12, weight: .medium)).padding(.horizontal, 10).frame(height: 25)
        .background(.primary.opacity(0.06), in: Capsule())
        .accessibilityLabel("浏览平台，\(feed.source.rawValue)").hoverHint("切换浏览平台")
      Spacer()
      if page == .browse {
        Menu {
          Picker("歌单排序", selection: $discovery.sortByPlays) {
            Text("平台推荐").tag(false)
            Text("本页播放量").tag(true)
          }.pickerStyle(.inline)
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "arrow.up.arrow.down").font(.system(size: 11, weight: .medium))
            Text(feed.sortByPlays ? "本页播放量" : "推荐").font(.system(size: 12, weight: .medium))
          }.frame(height: 26).contentShape(Rectangle())
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(.secondary)
          .hoverHint("歌单排序")
        Divider().frame(height: 13)
      }
      Glyph("arrow.clockwise", "刷新内容", 13) { feed.refresh() }.foregroundStyle(.secondary)
    }.frame(height: 32).id("top")
  }

  private func topics(width: CGFloat) -> some View {
    let labels = feed.source.topics
    let visible = Layout.visibleTopics(labels, selected: feed.topic, width: width)
    return HStack(spacing: width > 800 ? 26 : 20) {
      ForEach(visible, id: \.self) { i in
        TopicButton(title: labels[i], selected: feed.topic == i) { feed.selectTopic(i) }
      }
      if visible.count < labels.count {
        Spacer(minLength: 0)
        Menu {
          ForEach(labels.indices, id: \.self) { i in
            Button {
              feed.selectTopic(i)
            } label: {
              if feed.topic == i {
                Label(labels[i], systemImage: "checkmark")
              } else {
                Text(labels[i])
              }
            }
          }
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "square.grid.2x2").font(.system(size: 11))
            Text("全部分类").font(.system(size: 12))
          }.frame(height: 30).contentShape(Rectangle())
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(.secondary)
          .hoverHint("查看所有歌单分类")
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private var pagination: some View {
    HStack(spacing: 12) {
      Glyph("chevron.left", "上一页", 13) { feed.turnPage(-1) }
        .disabled(feed.page == 0)
      Text(feed.pageDescription)
        .font(.system(size: 13, weight: .medium)).monospacedDigit()
        .foregroundStyle(.secondary)
      Glyph("chevron.right", "下一页", 13) { feed.turnPage(1) }
        .disabled(feed.playlistPage?.hasMore != true)
    }.padding(.horizontal, 5).frame(height: 35)
      .background(.primary.opacity(0.045), in: Capsule())
      .frame(maxWidth: .infinity).padding(.top, 7)
  }

  func heading(_ title: String, _ target: Page) -> some View {
    Button {
      lib.go(target)
    } label: {
      HStack(spacing: 6) {
        Text(title).font(Design.sectionTitle)
        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
          .foregroundStyle(
            .secondary)
      }
    }.buttonStyle(.plain)
  }
  func gridItems(_ count: Int) -> [GridItem] {
    Array(repeating: GridItem(.flexible(), spacing: Design.gridGap, alignment: .top), count: count)
  }
  func grid(_ items: [Shelf], _ count: Int) -> some View {
    LazyVGrid(columns: gridItems(count), alignment: .leading, spacing: 22) {
      ForEach(items) { item in
        Button {
          feed.lastCard[page] = item.id
          lib.go(.shelf(item))
        } label: {
          CaptionedCover(
            art: item.art, title: item.title, subtitle: item.subtitle,
            plays: item.chart || item.plays == 0 ? nil : item.audience, playlist: !item.chart)
        }.buttonStyle(ArtworkButton()).hoverHint(
          "查看 " + item.title + (item.subtitle.isEmpty ? "" : " · " + item.subtitle)
        )
        .overlay(alignment: .topLeading) {
          if hovering == item || playRequest == item {
            Button {
              playRequest = playRequest == item ? nil : item
            } label: {
              Image(systemName: playRequest == item ? "stop.fill" : "play.fill").font(
                .system(size: 14, weight: .medium)
              ).foregroundStyle(.white).frame(width: 32, height: 32).background(
                .black.opacity(0.48), in: Circle())
            }.buttonStyle(.plain).padding(9).hoverHint(playRequest == item ? "取消加载" : "播放歌单")
          }
        }.animation(
          reduceMotion ? nil : Design.hover, value: hovering == item || playRequest == item
        ).onHover { over in if over { hovering = item } else if hovering == item { hovering = nil }
        }
      }
    }
  }
  func placeholder(_ count: Int) -> some View {
    HStack(spacing: 20) {
      ForEach(0..<count, id: \.self) { _ in
        RoundedRectangle(cornerRadius: 9).fill(.primary.opacity(0.055)).aspectRatio(
          1, contentMode: .fit)
      }
    }.overlay { ProgressView().controlSize(.small) }
  }
  func problem(_ error: String) -> some View {
    HStack {
      Text(error).foregroundStyle(.secondary)
      Button("重试") { feed.refresh() }
    }.padding(.vertical, 25)
  }
}

private struct TopicButton: View {
  let title: String
  let selected: Bool
  let action: () -> Void
  @State private var hovered = false

  var body: some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 13, weight: selected ? .semibold : .regular))
        .foregroundStyle(selected || hovered ? Color.primary : .secondary)
        .lineLimit(1).fixedSize()
        .frame(height: 32)
        .overlay(alignment: .bottom) {
          Capsule().fill(Color.primary.opacity(selected ? 0.82 : hovered ? 0.2 : 0))
            .frame(width: 16, height: 2)
        }
        .contentShape(Rectangle())
    }.buttonStyle(.plain).onHover { hovered = $0 }
      .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

struct CaptionedCover: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let art: String
  let title: String
  let subtitle: String
  var plays: String? = nil
  var playlist = false
  @State private var hover = false
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Cover(art, Design.coverRadius, seed: title).aspectRatio(1, contentMode: .fit)
        .overlay {
          RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(
            .primary.opacity(0.07))
        }
        .overlay(alignment: .bottomTrailing) {
          if let plays {
            Label(plays, systemImage: "play.fill").font(.system(size: 10, weight: .semibold))
              .foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 4)
              .background(.black.opacity(0.52), in: Capsule()).padding(7)
          }
        }
        .shadow(color: .black.opacity(hover ? 0.18 : 0.06), radius: hover ? 5 : 1, y: 3)
        .scaleEffect(hover && !reduceMotion ? 1.018 : 1).animation(
          reduceMotion ? nil : Design.hover, value: hover
        )
        .padding(.bottom, 4)
      Text(title).font(Design.cardTitle).lineLimit(
        playlist ? 2 : 1, reservesSpace: playlist
      ).fixedSize(horizontal: false, vertical: true)
      Text(subtitle).font(Design.detail).lineLimit(1).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(
      Rectangle()
    ).onHover {
      hover = $0
    }
  }
}

struct ChartPreview: View {
  @Environment(Library.self) private var lib
  @Environment(Player.self) private var player
  let shelf: Shelf
  let songs: [Song]?
  @Binding var request: Shelf?
  var body: some View {
    ZStack(alignment: .topTrailing) {
      Button {
        lib.go(.shelf(shelf))
      } label: {
        ZStack(alignment: .leading) {
          Cover(shelf.art, Design.coverRadius, seed: shelf.title)
          LinearGradient(
            colors: [.black.opacity(0.16), .black.opacity(0.66)], startPoint: .topTrailing,
            endPoint: .bottomLeading)
          VStack(alignment: .leading, spacing: 7) {
            Text(shelf.title).font(.system(size: 20, weight: .bold)).lineLimit(1).padding(
              .trailing, 28
            ).padding(.bottom, 9)
            if let songs, !songs.isEmpty {
              ForEach(0..<min(3, songs.count), id: \.self) { i in
                HStack(spacing: 9) {
                  Text(String(i + 1)).font(.system(size: 13, weight: .bold, design: .rounded))
                    .frame(width: 11)
                  (Text(songs[i].name).fontWeight(.medium)
                    + Text("  ·  " + songs[i].artist).foregroundColor(.white.opacity(0.77)))
                    .font(.system(size: 13)).lineLimit(1)
                }.frame(height: 18)
              }
            } else if songs == nil {
              ProgressView().controlSize(.small).tint(.white)
            } else {
              Text("查看榜单").font(.callout)
            }
          }.foregroundStyle(.white).shadow(color: .black.opacity(0.18), radius: 3, y: 1).padding(
            .horizontal, 17)
        }.frame(height: 158).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
          .contentShape(Rectangle())
      }.buttonStyle(ArtworkButton())
      Button {
        if request == shelf {
          request = nil
        } else if let cached = lib.discovery.fullCharts[shelf.id] {
          player.play(cached)
        } else if songs?.isEmpty == false {
          request = shelf
        } else {
          lib.go(.shelf(shelf))
        }
      } label: {
        Image(
          systemName: request == shelf
            ? "stop.fill" : songs?.isEmpty == false ? "play.fill" : "chevron.right"
        ).font(
          .system(size: 12, weight: .semibold)
        ).foregroundStyle(
          .white
        )
        .frame(width: 30, height: 30).background(.white.opacity(0.22), in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.32)))
      }.buttonStyle(ArtworkButton()).controlHint(
        (request == shelf ? "取消加载 " : songs?.isEmpty == false ? "播放 " : "查看 ") + shelf.title
      ).padding(14)
    }
  }
}
