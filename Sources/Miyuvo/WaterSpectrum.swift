import MetalKit
import SwiftUI

struct WaterSpectrum: View {
  @Environment(Player.self) private var player
  @Environment(\.colorScheme) private var scheme
  let palette: CoverPalette
  let active: Bool
  let animated: Bool
  @State private var renderer: WaterRenderer?
  @State private var unavailable = false

  var body: some View {
    let dark = scheme == .dark
    Group {
      if let renderer {
        WaterSurface(
          renderer: renderer, palette: palette, dark: dark,
          pulse: player.pulse, active: active, animated: animated)
      } else if unavailable {
        // Preserve a functional spectrum on machines without a Metal device.
        GeometryReader { geo in
          RecordSpectrum(palette: palette, style: .columns)
            .frame(width: geo.size.width * 0.76, height: geo.size.height * 0.5)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
      } else {
        Color.clear
      }
    }.task {
      let result = await WaterRenderer.shared.value
      guard !Task.isCancelled else { return }
      renderer = result
      unavailable = result == nil
    }
  }
}

private struct WaterSurface: NSViewRepresentable {
  let renderer: WaterRenderer
  let palette: CoverPalette
  let dark: Bool
  let pulse: PlaybackPulse
  let active: Bool
  let animated: Bool

  func makeCoordinator() -> Painter { Painter() }

  // Supersample at 1x so the narrow bevels and prism edges stay smooth.
  final class SurfaceView: MTKView {
    override func layout() {
      super.layout()
      let size = CGSize(width: ceil(bounds.width * 2), height: ceil(bounds.height * 2))
      if size != drawableSize, size.width > 0, size.height > 0 { drawableSize = size }
    }
  }

  func makeNSView(context: Context) -> MTKView {
    let view = SurfaceView(frame: .zero, device: renderer.device)
    view.autoResizeDrawable = false
    view.isPaused = true
    view.enableSetNeedsDisplay = true
    view.depthStencilPixelFormat = .depth32Float
    view.layer?.isOpaque = false
    view.clearColor = MTLClearColorMake(0, 0, 0, 0)
    view.preferredFramesPerSecond = 30
    view.delegate = context.coordinator
    return view
  }

  func updateNSView(_ view: MTKView, context: Context) {
    let painter = context.coordinator
    if !active && (painter.surface?.active == true || !animated) {
      painter.motion.stop(at: CACurrentMediaTime(), animated: animated)
    }
    painter.surface = self
    painter.ink = rgb(palette.ink)
    painter.light = rgb(palette.light)
    let idle = !active && !painter.motion.settling
    view.enableSetNeedsDisplay = idle
    view.isPaused = idle
    if idle { view.needsDisplay = true }
  }

  static func dismantleNSView(_ view: MTKView, coordinator: Painter) {
    view.isPaused = true
    view.delegate = nil
    view.releaseDrawables()
    coordinator.surface = nil
    coordinator.reflection = nil
  }

  private func rgb(_ color: Color) -> SIMD4<Float> {
    guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return .one }
    return SIMD4(Float(rgb.redComponent), Float(rgb.greenComponent), Float(rgb.blueComponent), 1)
  }

  @MainActor final class Painter: NSObject, MTKViewDelegate {
    var motion = WaterMotion()
    var surface: WaterSurface?
    var reflection: MTLTexture?
    var ink = SIMD4<Float>.zero
    var light = SIMD4<Float>.zero
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
      guard let scene = surface,
        let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
        let buffer = scene.renderer.queue.makeCommandBuffer()
      else { return }
      let width = drawable.texture.width
      let height = drawable.texture.height
      if reflection?.width != width || reflection?.height != height {
        reflection = scene.renderer.reflection(width: width, height: height)
      }
      guard let reflection else { return }
      let sample = motion.sample(scene.active ? scene.pulse.frame() : nil, at: CACurrentMediaTime())
      let state = SpatialSpectrum(sample)
      scene.renderer.render(
        state, pass: pass, mirror: reflection, buffer: buffer,
        ink: ink, light: light, dark: scene.dark)
      buffer.present(drawable)
      buffer.commit()
      if !scene.active && !motion.settling && !view.isPaused {
        view.isPaused = true
        view.enableSetNeedsDisplay = true
      }
    }
  }
}
