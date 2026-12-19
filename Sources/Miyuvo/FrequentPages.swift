import SwiftUI

/// Keep the two most commonly revisited lists mounted only while switching between them.
struct FrequentPages: View {
  let page: Page
  let paneWidth: CGFloat
  let focus: FocusState<Bool>.Binding
  @FocusState private var inactive: Bool
  @State private var visited = Set<Page>()
  var body: some View {
    ZStack {
      ForEach([Page.likes, .recent], id: \.self) { target in
        if target == page || visited.contains(target) {
          Content(
            page: target, paneWidth: paneWidth, filterFocus: target == page ? focus : $inactive
          )
          .opacity(target == page ? 1 : 0)
          .allowsHitTesting(target == page)
          .accessibilityHidden(target != page)
          .onAppear { visited.insert(target) }
        }
      }
    }
  }
}
