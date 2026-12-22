import MetalKit
import XCTest

@testable import Miyuvo

final class SpatialSpectrumTests: XCTestCase {
  func testEveryStereoBandLiftsItsOwnPrismFromRest() throws {
    let idle = SpatialSpectrum(PulseFrame())
    XCTAssertEqual(idle.lamps.count, 32)
    XCTAssertTrue(idle.lamps.allSatisfy { $0.z == $0.w })
    for i in 0..<16 {
      XCTAssertLessThan(idle.lamps[i].y, idle.lamps[i + 16].y)
    }
    var visited = Set<Int>()
    for band in 0..<16 {
      for left in [true, false] {
        var input = PulseFrame()
        if left { input.left[band] = 1 } else { input.right[band] = 1 }
        let scene = SpatialSpectrum(input)
        let changed = scene.lamps.indices.filter { scene.lamps[$0] != idle.lamps[$0] }
        XCTAssertEqual(changed.count, 1)
        let i = try XCTUnwrap(changed.first)
        visited.insert(i)
        let lamp = scene.lamps[i]
        XCTAssertEqual(lamp.x < 0, left)
        XCTAssertEqual(lamp.x, idle.lamps[i].x)
        XCTAssertEqual(lamp.y, idle.lamps[i].y)
        XCTAssertGreaterThan(lamp.z, lamp.w)
        XCTAssertEqual(scene.bass > 0, band < 2)
      }
    }
    XCTAssertEqual(visited.count, 32)
  }

  func testPauseSettlesWithoutMovingCameraAndCanResumeMidway() {
    var motion = WaterMotion()
    let live = PulseFrame(travel: 4, left: .one, right: .one)
    _ = motion.sample(live, at: 0)
    motion.stop(at: 1, animated: true)
    XCTAssertTrue(motion.settling)
    let fading = motion.sample(nil, at: 1.18)
    XCTAssertEqual(fading.left[0], 0.25, accuracy: 0.001)
    XCTAssertEqual(fading.travel, live.travel)
    XCTAssertEqual(motion.sample(live, at: 1.20).left, .one)
    XCTAssertFalse(motion.settling)
    motion.stop(at: 2, animated: true)
    let still = motion.sample(nil, at: 2.4)
    XCTAssertFalse(motion.settling)
    XCTAssertEqual(still.travel, live.travel)
    XCTAssertEqual(still.left, .zero)
    XCTAssertEqual(still.right, .zero)
    _ = motion.sample(live, at: 3)
    motion.stop(at: 3, animated: false)
    XCTAssertEqual(motion.sample(nil, at: 3).left, .zero)
    XCTAssertFalse(motion.settling)
  }

  // Exercise the actual Metal programs and depth buffers, including both
  // render passes. Check that the geometry clears the viewport at full scale.
  func testRealWaterAndGlassRenderWithHeadroomAndReflections() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("No Metal device") }
    let renderer = try XCTUnwrap(try WaterRenderer(device))
    let w = 512
    let h = 408
    let mirror = try XCTUnwrap(renderer.reflection(width: w, height: h))
    let texture = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
    texture.storageMode = .private
    texture.usage = .renderTarget
    let pass = MTLRenderPassDescriptor()
    pass.depthAttachment.texture = try XCTUnwrap(device.makeTexture(descriptor: texture))
    texture.storageMode = .shared
    texture.pixelFormat = .bgra8Unorm
    let output = try XCTUnwrap(device.makeTexture(descriptor: texture))
    pass.colorAttachments[0].texture = output
    pass.colorAttachments[0].storeAction = .store
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
    func render(_ frame: PulseFrame, dark: Bool) throws -> [UInt32] {
      let buffer = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      renderer.render(
        SpatialSpectrum(frame), pass: pass, mirror: mirror, buffer: buffer,
        ink: SIMD4(0.16, 0.42, 0.76, 1), light: SIMD4(0.54, 0.52, 0.94, 1), dark: dark)
      buffer.commit()
      buffer.waitUntilCompleted()
      XCTAssertEqual(buffer.status, .completed, "\(String(describing: buffer.error))")
      var pixels = [UInt32](repeating: 0, count: w * h)
      output.getBytes(
        &pixels, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
      return pixels
    }
    for dark in [true, false] {
      let still = try render(PulseFrame(), dark: dark)
      let water = (w * h * 2 / 3)..<(w * h * 4 / 5)
      XCTAssertTrue(water.contains { still[$0] != 0 })
      for travel in [0.0, 4.0, 12.0] {
        let live = try render(PulseFrame(travel: travel, left: .one, right: .one), dark: dark)
        XCTAssertFalse(live.prefix(w * 4).contains { $0 >> 24 > 20 })
        XCTAssertFalse(live.suffix(w * 4).contains { $0 >> 24 > 20 })
        XCTAssertTrue(live.prefix(w * h / 4).contains { $0 >> 24 == 255 })
        XCTAssertGreaterThan(water.filter { live[$0] != still[$0] }.count, w * 10)
      }
    }
  }

  @MainActor func testSwitchingWaterKeepsTheTonearmPreference() {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let player = Player(Library(root: dir), system: false)
    defer { player.shutdown() }
    for saved in [true, false] {
      player.showTonearm = saved
      for style in PulseStyle.allCases {
        player.pulseStyle = style
        player.showPulse = true
        XCTAssertEqual(player.usesWater, style == .spatial)
        player.showPulse = false
        XCTAssertFalse(player.usesWater)
        XCTAssertEqual(player.showTonearm, saved)
      }
    }
  }

  func testStyleIsDiscoverableWithoutChangingSavedStyleNames() {
    for key in ["columns", "strings", "minimal", "spatial"] {
      XCTAssertNotNil(PulseStyle(rawValue: key))
    }
    for query in ["立体", "3D", "三维", "立体光柱", "水面", "水波", "倒影"] {
      XCTAssertTrue(Setting.results(query).contains(.style))
    }
  }
}
