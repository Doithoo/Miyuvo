import SwiftUI

/// Use the icon's foreground alone where macOS or the host view supplies the tint.
struct SoloMark: View {
  var body: some View {
    Image(nsImage: Self.monogram).renderingMode(.template)
  }

  static let monogram: NSImage = {
    let file = Bundle.main.url(forResource: "Solo", withExtension: "svg")
      ?? URL(fileURLWithPath: "Resources/Miyuvo.icon/Assets/Solo.svg")
    let glyph = NSImage(contentsOf: file)
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
      guard let glyph else {
        NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?.draw(in: rect)
        return true
      }
      // Trim the tile's safe area to give the 18 pt template a centered 16 pt silhouette.
      let frame = rect.insetBy(dx: -2, dy: -2).offsetBy(dx: 0.25, dy: -0.25)
      glyph.draw(in: frame)
      return true
    }
    image.isTemplate = true
    return image
  }()
}
