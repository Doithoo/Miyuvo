import SwiftUI

// Keep the recent list warm during quick sidebar changes. The favorites page can
// contain a full page of rows, so retain it only while alternating between
// these two lists. No network, search or arbitrary playlist pages are cached.
struct LibraryPane: View {
  @Environment(Library.self) private var lib
  let width: CGFloat
  @State private var loaded = Set<Page>()
  @AppStorage("rememberScroll") private var rememberScroll = true
  private let frequent: [Page] = [.recent, .likes]

  var body: some View {
    let page = lib.page
    ZStack {
      ForEach(frequent, id: \.self) { key in
        if page == key
          || (rememberScroll && loaded.contains(key)
            && (key == .recent || page == .recent))
        {
          StableList(page: key, width: width).equatable()
            .opacity(key == page ? 1 : 0)
            .allowsHitTesting(key == page)
            .accessibilityHidden(key != page)
        }
      }
      if !frequent.contains(page) { current }
    }
    .onChange(of: page, initial: true) { old, new in
      if old != new { lib.searchFocus.dismiss() }
      if frequent.contains(new) {
        if !loaded.contains(new) { loaded.insert(new) }
      } else if loaded.contains(.likes) {
        loaded.remove(.likes)
      }
    }
    .task(id: page) {
      // Drop hidden rows, menus and image references after a navigation burst.
      // ListExit has already saved the anchor, sort order, filter and page.
      guard rememberScroll, loaded.contains(where: { $0 != page }) else { return }
      do { try await Task.sleep(for: .seconds(12)) } catch { return }
      guard !Task.isCancelled, lib.page == page else { return }
      loaded = loaded.filter { $0 == page }
    }
  }

  private var current: some View {
    Group {
      if lib.page == .memories {
        MusicJournal(paneWidth: width, saved: lib.windowJournal)
      } else if AppNetwork.shared.offline && lib.page.requiresNetwork {
        ContentUnavailableView {
          Label("离线播放", systemImage: "wifi.slash")
        } description: {
          Text("可收听本地和已下载的音乐。")
        } actions: {
          Button("已下载") { lib.go(.downloads) }
          Button("本地音乐") { lib.go(.local) }
          Button("恢复在线") { AppNetwork.shared.offline = false }
        }
      } else if case .directories(let albums) = lib.page {
        CollectionBrowser(
          albums: albums, width: width, query: lib.windowQuery ?? "")
      } else if lib.exploring {
        ExploreView(page: lib.page)
      } else {
        Content(
          page: lib.page, paneWidth: width, saved: lib.windowList)
      }
    }.id(lib.page)
  }
}

private struct StableList: View, Equatable {
  let page: Page
  let width: CGFloat
  @Environment(Library.self) private var library
  static func == (lhs: Self, rhs: Self) -> Bool { lhs.page == rhs.page && lhs.width == rhs.width }
  var body: some View { Content(page: page, paneWidth: width, saved: library.windowList) }
}
