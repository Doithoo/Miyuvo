import simd

// Two banks of 16 square columns, separated in depth. The lower frequencies
// are at the centre of the back bank, treble at the front, bass on the water.
struct SpatialSpectrum {
  private(set) var lamps: [SIMD4<Float>] = []  // x, z, height, side (world units)
  let phase: Float
  let bass: Float

  init(_ frame: PulseFrame) {
    phase = Float(frame.travel)
    bass = (frame.left[0] + frame.right[0] + frame.left[1] + frame.right[1]) * 0.25
    lamps.reserveCapacity(32)
    for row in 0..<2 {
      for i in 0..<16 {
        let band = (i < 8 ? 7 - i : i - 8) + row * 8
        let level = i < 8 ? frame.left[band] : frame.right[band]
        let u = (Float(i) - 7.5) / 8
        let x = u * 0.965 + (row == 0 ? -0.021 : 0.021)
        let z = 0.16 * sin(3.72 * u + 0.42) + (row == 0 ? -0.24 : 0.125)
        let reach: Float = row == 0 ? 0.865 : 0.47
        let height = 0.073 + reach * (1 - 0.37 * u * u) * pow(level, 0.86)
        lamps.append(SIMD4(x, z, height, 0.073))
      }
    }
  }
}

// Keep the same viewpoint on pause. The prisms ease back into cubes, then
// the view stops its display link. Occlusion and reduced motion stop it at once.
struct WaterMotion {
  private var last = PulseFrame()
  private var start: Double?
  var settling: Bool { start != nil }

  mutating func stop(at time: Double, animated: Bool) {
    if animated {
      if start == nil { start = time }
    } else {
      last = PulseFrame(travel: last.travel)
      start = nil
    }
  }

  mutating func sample(_ input: PulseFrame?, at time: Double) -> PulseFrame {
    if let input {
      last = input
      start = nil
    }
    guard let start else { return last }
    let amount = Float(min(1, max(0, (time - start) / 0.36)))
    let remaining = (1 - amount) * (1 - amount)
    if amount == 1 { stop(at: time, animated: false) }
    return PulseFrame(
      travel: last.travel, left: last.left * remaining, right: last.right * remaining)
  }
}
