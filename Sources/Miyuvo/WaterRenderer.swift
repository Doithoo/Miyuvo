import MetalKit

// One shared set of pipelines. Each view owns its reflection target, never a
// copy of the audio buffers. Compile without blocking the main actor.
final class WaterRenderer: Sendable {
  @MainActor private static var build: Task<WaterRenderer?, Never>?
  @MainActor static var shared: Task<WaterRenderer?, Never> {
    if let build { return build }
    let job = Task.detached(priority: .userInitiated) { () -> WaterRenderer? in
      guard let device = MTLCreateSystemDefaultDevice() else { return nil }
      return try? WaterRenderer(device)
    }
    build = job
    return job
  }
  // In-flight frames and visible surfaces own their renderer independently.
  @MainActor static func discardCache() { build = nil }

  let device: MTLDevice
  let queue: MTLCommandQueue
  private let glass, water, glow: MTLRenderPipelineState
  private let depth: MTLDepthStencilState
  // Immutable index data, never mapped or modified after initial upload.
  nonisolated(unsafe) private let mesh: MTLBuffer
  private let indexCount: Int
  static let cells = 160

  init?(_ device: MTLDevice) throws {
    guard let queue = device.makeCommandQueue() else { return nil }
    let library = try device.makeLibrary(source: Self.shader, options: nil)
    func pipeline(_ name: String, bloom: Bool = false) throws -> MTLRenderPipelineState {
      let desc = MTLRenderPipelineDescriptor()
      desc.vertexFunction = library.makeFunction(name: name + "Vertex")
      desc.fragmentFunction = library.makeFunction(name: name + "Fragment")
      desc.depthAttachmentPixelFormat = .depth32Float
      let color = desc.colorAttachments[0]!
      color.pixelFormat = .bgra8Unorm
      if bloom {
        color.isBlendingEnabled = true
        color.destinationRGBBlendFactor = .one
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
      }
      return try device.makeRenderPipelineState(descriptor: desc)
    }
    let descriptor = MTLDepthStencilDescriptor()
    descriptor.depthCompareFunction = .less
    descriptor.isDepthWriteEnabled = true
    guard let depth = device.makeDepthStencilState(descriptor: descriptor) else { return nil }
    self.depth = depth
    glass = try pipeline("glass")
    water = try pipeline("water")
    glow = try pipeline("glow", bloom: true)
    // The same vertices are shared by adjacent triangles on the surface.
    var indices = [UInt16]()
    indices.reserveCapacity(Self.cells * Self.cells * 6)
    let stride = UInt16(Self.cells + 1)
    for z in 0..<Self.cells {
      for x in 0..<Self.cells {
        let p = UInt16(z) * stride + UInt16(x)
        indices += [p, p + 1, p + stride, p + 1, p + stride + 1, p + stride]
      }
    }
    guard
      let buffer = device.makeBuffer(
        bytes: indices, length: indices.count * MemoryLayout<UInt16>.stride)
    else { return nil }
    mesh = buffer
    indexCount = indices.count
    self.device = device
    self.queue = queue
  }

  func reflection(width: Int, height: Int) -> MTLTexture? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
    desc.storageMode = .private
    desc.usage = [.renderTarget, .shaderRead]
    return device.makeTexture(descriptor: desc)
  }

  func render(
    _ frame: SpatialSpectrum, pass: MTLRenderPassDescriptor, mirror: MTLTexture,
    buffer: MTLCommandBuffer, ink: SIMD4<Float>, light: SIMD4<Float>, dark: Bool
  ) {
    let size = SIMD4<Float>(Float(mirror.width), Float(mirror.height), frame.phase, frame.bass)
    func draw(_ target: MTLRenderPassDescriptor, reflected: Bool) {
      guard let encoder = buffer.makeRenderCommandEncoder(descriptor: target) else { return }
      encoder.setDepthStencilState(depth)
      let params: [SIMD4<Float>] = [
        size, ink, light,
        SIMD4(dark ? 1 : 0, reflected ? -1 : 1, Float(Self.cells), 0),
      ]
      params.withUnsafeBytes {
        encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 0)
        encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0)
      }
      frame.lamps.withUnsafeBytes {
        encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 1)
      }
      if !reflected {
        encoder.setRenderPipelineState(water)
        encoder.setFragmentTexture(mirror, index: 0)
        encoder.drawIndexedPrimitives(
          type: .triangle, indexCount: indexCount,
          indexType: .uint16, indexBuffer: mesh, indexBufferOffset: 0)
      }
      encoder.setRenderPipelineState(glass)
      encoder.drawPrimitives(
        type: .triangle, vertexStart: 0, vertexCount: 36, instanceCount: frame.lamps.count)
      encoder.setDepthStencilState(nil)
      encoder.setRenderPipelineState(glow)
      encoder.drawPrimitives(
        type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: frame.lamps.count)
      encoder.endEncoding()
    }
    let reflection = MTLRenderPassDescriptor()
    reflection.colorAttachments[0].texture = mirror
    reflection.colorAttachments[0].loadAction = .clear
    reflection.colorAttachments[0].storeAction = .store
    reflection.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
    reflection.depthAttachment.texture = pass.depthAttachment.texture
    reflection.depthAttachment.loadAction = .clear
    draw(reflection, reflected: true)
    pass.depthAttachment.loadAction = .clear
    draw(pass, reflected: false)
  }
}
