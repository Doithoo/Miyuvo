import SwiftUI
import XCTest

@testable import Miyuvo

final class VinylTonearmTests: XCTestCase {
  func testStylusStaysInGroovesAndParksOffTheDisc() {
    func radius(_ angle: Double) -> CGFloat {
      let pivot = TonearmGeometry.pivot
      let mount = TonearmGeometry.cartridge
      let tip = CGPoint(x: 0, y: 25)
        .applying(CGAffineTransform(rotationAngle: TonearmGeometry.tilt.radians))
      let offset = CGPoint(x: mount.x + tip.x, y: mount.y + tip.y)
        .applying(CGAffineTransform(rotationAngle: angle * .pi / 180))
      return hypot(pivot.x + offset.x, pivot.y + offset.y) * 2 / TonearmGeometry.diameter
    }
    var last = radius(TonearmGeometry.parked)
    XCTAssertGreaterThan(last, 1.06)
    for second in 0...240 {
      let distance = radius(TonearmGeometry.angle(elapsed: Double(second), duration: 240))
      XCTAssertTrue((0.60...0.92).contains(distance))
      XCTAssertLessThan(distance, last)
      last = distance
    }
    XCTAssertLessThan(last, 0.62)
  }

  @MainActor func testArmFitsNarrowAndWideLayoutsAndLeavesLabelClear() throws {
    for diameter: CGFloat in [184, 200, 295, 356, 412] {
      let frame = ceil(diameter * 1.25)
      for angle in [TonearmGeometry.parked, 0, 10.5, 21] {
        let view = TonearmAssembly(side: diameter, degrees: angle, lifted: angle < 0)
          .frame(width: frame, height: frame)
        let renderer = ImageRenderer(content: view)
        let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        let scale = diameter / TonearmGeometry.diameter
        let pivot = TonearmGeometry.pivot
        let x = Int((frame / 2 + pivot.x * scale).rounded())
        let y = Int((frame / 2 + pivot.y * scale).rounded())
        XCTAssertGreaterThan(try XCTUnwrap(bitmap.colorAt(x: x, y: y)).alphaComponent, 0.9)
        for row in stride(from: 0, to: Int(frame), by: 2) {
          let dy = CGFloat(row) - frame / 2
          if abs(dy) < diameter / 4 {
            let extent = sqrt(pow(diameter / 4, 2) - dy * dy)
            let edge = Int(frame / 2 + extent)
            XCTAssertLessThan(try XCTUnwrap(bitmap.colorAt(x: edge, y: row)).alphaComponent, 0.03)
          }
          XCTAssertLessThan(
            try XCTUnwrap(bitmap.colorAt(x: Int(frame) - 1, y: row)).alphaComponent, 0.1)
        }
      }
    }
  }

  func testInvalidDurationsAndSeekingPastTrackBounds() {
    for duration in [0, -1, Double.nan, .infinity] {
      XCTAssertEqual(TonearmGeometry.angle(elapsed: 30, duration: duration), 0)
    }
    for time in [-1, Double.nan, .infinity] {
      XCTAssertEqual(TonearmGeometry.angle(elapsed: time, duration: 120), 0)
    }
    XCTAssertEqual(TonearmGeometry.angle(elapsed: 60, duration: 120), 10.5)
    XCTAssertEqual(TonearmGeometry.angle(elapsed: 130, duration: 120), 21)
  }

  func testCoastSlowsAndStopsWithoutJumpingOnQuickResume() {
    var clock = VinylRotation()
    clock.setSpinning(true, at: 0)
    clock.setSpinning(false, at: 10, coast: true)
    XCTAssertTrue(clock.coasting)
    XCTAssertEqual(clock.degrees(at: 10), 120)
    let halfway = clock.degrees(at: 10.16)
    XCTAssertEqual(halfway, 121.44, accuracy: 0.001)
    XCTAssertEqual(clock.degrees(at: 100), 121.92, accuracy: 0.001)
    clock.setSpinning(true, at: 10.16)
    XCTAssertFalse(clock.coasting)
    XCTAssertEqual(clock.degrees(at: 10.16), halfway)
    XCTAssertEqual(clock.degrees(at: 11.16), halfway + 12, accuracy: 0.001)
    clock.setSpinning(false, at: 11.16)
    XCTAssertFalse(clock.coasting)
    XCTAssertEqual(clock.degrees(at: 100), halfway + 12, accuracy: 0.001)
  }

  @MainActor func testCuesReactToPlaybackAndTrackChangesOnly() {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let player = Player(Library(root: root), system: false)
    defer { player.shutdown() }
    func cue() -> TonearmCue { TonearmCue(player, reduce: false) }
    let radio = Catalog.stations[0]
    var local = radio
    local.source = "local"
    local.id = "one"
    var other = local
    other.id = "two"
    player.queue = [local, other, radio]
    XCTAssertTrue(player.showTonearm)
    XCTAssertNil(cue().track)
    player.playing = true
    let first = cue()
    XCTAssertEqual(first.track, "one")
    for style in PulseStyle.allCases {
      player.pulseStyle = style
      player.progress.elapsed += 1
      XCTAssertEqual(cue(), first)
    }
    player.showTonearm = false
    XCTAssertTrue(player.motionActive(reduce: false))
    XCTAssertTrue(player.showPulse)
    player.showTonearm = true
    player.index = 1
    XCTAssertEqual(cue().track, "two")
    player.waiting = true
    XCTAssertNil(cue().track)
    player.waiting = false
    player.failure = "failed"
    XCTAssertNil(cue().track)
    player.failure = nil
    player.index = 2
    XCTAssertNil(cue().track)
    player.index = 0
    XCTAssertTrue(cue().animated)
    player.visualsVisible = false
    XCTAssertFalse(cue().animated)
    player.visualsVisible = true
    player.showPulse = false
    XCTAssertFalse(cue().animated)
    player.showPulse = true
    let staticCue = TonearmCue(player, reduce: true)
    XCTAssertFalse(staticCue.animated)
    XCTAssertEqual(staticCue.track, first.track)
    XCTAssertTrue(Setting.results("唱针").contains(.tonearm))
  }
}
