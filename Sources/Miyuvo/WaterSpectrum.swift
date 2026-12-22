import MetalKit
import SwiftUI

// Budget only the rendering surface. Physics and audio retain their own clocks.
struct WaterQuality: Equatable {
  let scale: CGFloat
  let fps: Int

  static func choose(
    width: CGFloat, lowPower: Bool, thermal: ProcessInfo.ThermalState, busy: Bool
  ) -> Self {
    if thermal == .critical { return Self(scale: 1, fps: 15) }
    if thermal == .serious || lowPower || busy { return Self(scale: 1.5, fps: 20) }
    if width < 430 { return Self(scale: 1.75, fps: 24) }
    return Self(scale: 2, fps: 30)
  }
}

struct WaterFrameLoad {
  private var last = 0.0
  private var debt = 0
  private var recoverAfter = 0.0
  private(set) var busy = false

  // A single late frame or a pause must not trigger a texture resize.
  mutating func record(at now: Double, fps: Int) -> Bool {
    defer { last = now }
    let interval = now - last
    guard last > 0, interval > 0, interval < 0.5 else {
      debt = 0
      return false
    }
    let late = interval * Double(fps) > 1.5
    debt = min(12, max(0, debt + (late ? 2 : -1)))
    if debt >= 12 {
      recoverAfter = now + 12
      if !busy {
        busy = true
        return true
      }
    } else if busy && debt == 0 && now >= recoverAfter {
      busy = false
      return true
    }
    return false
  }
}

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

  final class SurfaceView: MTKView {
    var load = WaterFrameLoad()

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      let center = NotificationCenter.default
      center.removeObserver(self, name: .NSProcessInfoPowerStateDidChange, object: nil)
      center.removeObserver(self, name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
      guard window != nil else { return }
      for name in [Notification.Name.NSProcessInfoPowerStateDidChange,
                   ProcessInfo.thermalStateDidChangeNotification] {
        center.addObserver(self, selector: #selector(systemChanged), name: name, object: nil)
      }
      applyBudget()
    }

    @objc nonisolated private func systemChanged() {
      DispatchQueue.main.async { [weak self] in self?.applyBudget() }
    }

    override func layout() {
      super.layout()
      applyBudget()
    }

    func applyBudget() {
      guard bounds.width > 0, bounds.height > 0 else { return }
      let info = ProcessInfo.processInfo
      let budget = WaterQuality.choose(
        width: bounds.width, lowPower: info.isLowPowerModeEnabled,
        thermal: info.thermalState, busy: load.busy)
      if preferredFramesPerSecond != budget.fps { preferredFramesPerSecond = budget.fps }
      let size = CGSize(
        width: ceil(bounds.width * budget.scale), height: ceil(bounds.height * budget.scale))
      if size != drawableSize {
        drawableSize = size
        if isPaused { needsDisplay = true }
      }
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
      guard let scene = surface else { return }
      if scene.active, let target = view as? SurfaceView {
        let fps = max(1, target.preferredFramesPerSecond)
        if target.load.record(at: CACurrentMediaTime(), fps: fps) {
          target.needsLayout = true
        }
      }
      guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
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
      if !scene.active && !motion.settling {
        if !view.isPaused {
          view.isPaused = true
          view.enableSetNeedsDisplay = true
        }
        // The committed command buffer retains the texture until it finishes.
        self.reflection = nil
      }
    }
  }
}
