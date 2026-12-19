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
  @Environment(\.activeAccent) private var accent
  @Environment(Library.self) private var lib
  @Environment(Player.self) private var player
  let page: Page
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
            if page != .browse {
              VStack(alignment: .leading, spacing: 13) {
                browseHeader
                HStack(spacing: 20) {
                  ForEach(Shelf.highlights(feed.source)) { item in
                    ChartPreview(shelf: item, songs: feed.previews[item.id])
                  }
                }
              }
            }
            if page != .charts {
              VStack(alignment: .leading, spacing: 13) {
                if home {
                  heading("热门歌单", .browse)
                } else {
                  VStack(alignment: .leading, spacing: 9) {
                    browseHeader
                    topics(width: geo.size.width - 2 * inset)
                  }.padding(.bottom, 4)
                }
                if let error = feed.browsingError {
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
                }
                if !home, feed.playlistPage != nil || feed.page > 0 {
                  pagination
                }
              }
            }
            if page == .charts {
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
            if home {
              if !lib.data.recent.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                  heading("最近播放", .recent)
                  let recent = Array(lib.data.recent.prefix(columns))
                  LazyVGrid(columns: gridItems(columns), alignment: .leading, spacing: 15) {
                    ForEach(recent.indices, id: \.self) { i in
                      let song = recent[i]
                      let row = TrackSelection(id: song.id, position: i)
                      CaptionedCover(art: song.art, title: song.name, subtitle: song.artist)
                        .background(
                          highlighted == row ? accent.opacity(0.12) : .clear,
                          in: RoundedRectangle(cornerRadius: 14).inset(by: -5)
                        )
                        .trackGestures(selected: highlighted == row) {
                          highlighted = row
                        } play: {
                          player.play(lib.data.recent, at: i)
                        }.hoverHint("双击播放 " + song.name + " · " + song.artist)
                    }
                  }
                }
              }
              VStack(alignment: .leading, spacing: 12) {
                Text("按风格听").font(.system(size: 17, weight: .semibold))
                LazyVGrid(columns: gridItems(columns), alignment: .leading, spacing: 18) {
                  ForEach([Mix.sunset] + Mix.all) { mix in
                    Button {
                      lib.go(.mix(mix))
                    } label: {
                      CaptionedCover(art: mix.id, title: mix.name, subtitle: mix.label)
                    }.buttonStyle(ArtworkButton()).hoverHint("查看 " + mix.name + " · " + mix.label)
                  }
                }
              }
            }
          }.padding(.horizontal, inset).padding(.top, 16).padding(.bottom, Layout.endSpace)
        }
        .onAppear {
          if let id = feed.lastCard[page] { scroll.scrollTo(id, anchor: .center) }
        }
        .onChange(of: feed.query) { _, _ in
          feed.lastCard[page] = nil
          scroll.scrollTo("top", anchor: .top)
        }
      }
    }
    .task(id: feed.query) {
      if page == .browse {
        await feed.loadLists(home: false)
      } else {
        async let previews: Void = feed.highlights()
        if home { await feed.loadLists(home: true) } else { await feed.loadCharts() }
        await previews
        if home, !Task.isCancelled, player.canSuggestQueue, player.queue.isEmpty,
          feed.source == .audius || lib.active != nil,
          let songs = Shelf.highlights(feed.source).compactMap({ feed.previews[$0.id] }).first(
            where: { !$0.isEmpty })
        {
          player.queue = songs
          player.progress.duration = songs[0].duration
        }
      }
    }
  }

  private var browseHeader: some View {
    @Bindable var discovery = feed
    return HStack(spacing: 12) {
      if home {
        heading("热门榜单", .charts)
      } else {
        Text(page.title).font(.system(size: 23, weight: .bold))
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
      Glyph("arrow.clockwise", "刷新内容", 13) { feed.clear() }.foregroundStyle(.secondary)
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
        Text(title).font(.system(size: 17, weight: .semibold))
        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
          .foregroundStyle(
            .secondary)
      }
    }.buttonStyle(.plain)
  }
  func gridItems(_ count: Int) -> [GridItem] {
    Array(repeating: GridItem(.flexible(), spacing: 20, alignment: .top), count: count)
  }
  func grid(_ items: [Shelf], _ count: Int) -> some View {
    LazyVGrid(columns: gridItems(count), alignment: .leading, spacing: 22) {
      ForEach(items) { item in
        Button {
          if !home { feed.lastCard[page] = item.id }
          lib.go(.shelf(item))
        } label: {
          CaptionedCover(
            art: item.art, title: item.title, subtitle: item.subtitle,
            plays: item.chart || item.plays == 0 ? nil : item.audience, playlist: !item.chart)
        }.buttonStyle(ArtworkButton()).hoverHint(
          "查看 " + item.title + (item.subtitle.isEmpty ? "" : " · " + item.subtitle))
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
      Button("重试") { feed.clear() }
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
  let art: String
  let title: String
  let subtitle: String
  var plays: String? = nil
  var playlist = false
  @State private var hover = false
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Cover(art, 9).aspectRatio(1, contentMode: .fit)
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
        .offset(y: hover ? -2 : 0).animation(.easeOut(duration: 0.16), value: hover)
        .padding(.bottom, 4)
      Text(title).font(.system(size: 13, weight: .medium)).lineLimit(
        playlist ? 2 : 1, reservesSpace: playlist
      ).fixedSize(horizontal: false, vertical: true)
      Text(subtitle).font(.system(size: 12)).lineLimit(1).foregroundStyle(.secondary)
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
  var body: some View {
    ZStack(alignment: .topTrailing) {
      Button {
        lib.go(.shelf(shelf))
      } label: {
        ZStack(alignment: .leading) {
          Cover(shelf.art, 11)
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
        if let songs, !songs.isEmpty { player.play(songs) } else { lib.go(.shelf(shelf)) }
      } label: {
        Image(systemName: songs?.isEmpty == false ? "play.fill" : "chevron.right").font(
          .system(size: 12, weight: .semibold)
        ).foregroundStyle(
          .white
        )
        .frame(width: 30, height: 30).background(.white.opacity(0.22), in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.32)))
      }.buttonStyle(ArtworkButton()).controlHint(
        (songs?.isEmpty == false ? "播放 " : "查看 ") + shelf.title
      ).padding(14)
    }
  }
}
