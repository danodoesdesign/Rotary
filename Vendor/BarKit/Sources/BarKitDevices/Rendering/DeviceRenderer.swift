import CoreGraphics
import Metal
import OSLog
import Synchronization
import simd

/// Draws devices with Metal, to a view or to an image. There is one: the
/// shaders are compiled once per app.
final class DeviceRenderer: Sendable {
    /// `nil` on a Mac with no usable GPU, such as a virtual machine; a stage
    /// is then an empty grid.
    static let shared: DeviceRenderer? = {
        do {
            return try DeviceRenderer()
        } catch {
            Logger(subsystem: "BarKit", category: "devices")
                .error("Devices cannot be drawn: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }()

    static let colourFormat = MTLPixelFormat.bgra8Unorm
    static let depthFormat = MTLPixelFormat.depth32Float
    static let samples = 4

    enum Problem: Error {
        case noGPU
        case outOfMemory
    }

    let gpu: any MTLDevice
    let queue: any MTLCommandQueue
    private let isTraced: Bool
    private let colour: any MTLRenderPipelineState
    private let shadow: any MTLRenderPipelineState
    private let silhouette: any MTLRenderPipelineState
    private let openness: (any MTLComputePipelineState)?
    private let nearest: any MTLDepthStencilState
    private let ignoringDepth: any MTLDepthStencilState
    /// The shapes somebody is showing. Nothing here keeps one.
    private let shapes = Mutex<[String: Shown]>([:])
    /// The shapes of pictures, which are asked for again and again. An app
    /// with live stages takes none.
    private let pictured = Mutex<[String: DeviceShape]>([:])

    private struct Shown {
        weak var shape: DeviceShape?
    }

    private init() throws {
        guard let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue() else {
            throw Problem.noGPU
        }
        self.gpu = gpu
        self.queue = queue
        isTraced = gpu.supportsRaytracing && gpu.supportsRaytracingFromRender

        let library = try gpu.makeLibrary(source: DeviceShader.source, options: nil)
        let constants = MTLFunctionConstantValues()
        var traced = isTraced
        constants.setConstantValue(&traced, type: .bool, index: 0)
        let function = { (name: String) in try library.makeFunction(name: name, constantValues: constants) }

        let device = MTLRenderPipelineDescriptor()
        device.vertexFunction = try function("deviceCorner")
        device.fragmentFunction = try function("deviceColour")
        device.rasterSampleCount = Self.samples
        device.colorAttachments[0].pixelFormat = Self.colourFormat
        device.depthAttachmentPixelFormat = Self.depthFormat
        colour = try gpu.makeRenderPipelineState(descriptor: device)

        // Drawn after the device but under it: it only fills in behind
        // whatever is already there, which a ghost leaves room for.
        let page = MTLRenderPipelineDescriptor()
        page.vertexFunction = try function("shadowPage")
        page.fragmentFunction = try function("shadowColour")
        page.rasterSampleCount = Self.samples
        page.depthAttachmentPixelFormat = Self.depthFormat
        page.colorAttachments[0].pixelFormat = Self.colourFormat
        page.colorAttachments[0].isBlendingEnabled = true
        page.colorAttachments[0].sourceRGBBlendFactor = .oneMinusDestinationAlpha
        page.colorAttachments[0].sourceAlphaBlendFactor = .oneMinusDestinationAlpha
        page.colorAttachments[0].destinationRGBBlendFactor = .one
        page.colorAttachments[0].destinationAlphaBlendFactor = .one
        shadow = try gpu.makeRenderPipelineState(descriptor: page)

        let flat = MTLRenderPipelineDescriptor()
        flat.vertexFunction = try function("shadowCorner")
        flat.fragmentFunction = try function("shadowShape")
        flat.colorAttachments[0].pixelFormat = .r8Unorm
        silhouette = try gpu.makeRenderPipelineState(descriptor: flat)

        openness = isTraced ? try gpu.makeComputePipelineState(function: function("deviceOpenness")) : nil

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        guard let nearest = gpu.makeDepthStencilState(descriptor: depth),
            let ignoringDepth = gpu.makeDepthStencilState(descriptor: MTLDepthStencilDescriptor())
        else { throw Problem.outOfMemory }
        self.nearest = nearest
        self.ignoringDepth = ignoringDepth
    }

    // MARK: Shapes

    /// The model's shape, built if nobody has it. That takes about a tenth of
    /// a second, so a live stage asks away from the main thread. It is gone
    /// again once nobody holds on to it.
    func shape(for model: DeviceModel) -> DeviceShape? {
        shapes.withLock { shapes in
            if let shape = shapes[model.id]?.shape { return shape }
            let shape = build(model.parts())
            shapes[model.id] = Shown(shape: shape)
            return shape
        }
    }

    private func build(_ parts: [DevicePart]) -> DeviceShape? {
        var corners: [DeviceShape.Corner] = []
        var triangles: [UInt32] = []
        var finishes: [DeviceShape.Finish] = []
        for part in parts {
            let offset = UInt32(corners.count)
            corners += zip(part.mesh.positions, part.mesh.normals).map { place, normal in
                DeviceShape.Corner(
                    place: MTLPackedFloat3(place), normal: MTLPackedFloat3(normal), finish: UInt32(finishes.count))
            }
            triangles += part.mesh.triangles.map { $0 + offset }
            finishes.append(
                DeviceShape.Finish(
                    colour: MTLPackedFloat3(part.finish.linear), roughness: Float(part.finish.roughness),
                    metal: part.finish.isMetal ? 1 : 0, glow: Float(part.finish.glow),
                    isPressed: part.isPressed ? 1 : 0))
        }
        guard !triangles.isEmpty, let cornerBuffer = buffer(corners), let triangleBuffer = buffer(triangles),
            let finishBuffer = buffer(finishes)
        else { return nil }
        let size = corners.reduce(0) { max($0, abs($1.place.x), abs($1.place.y), abs($1.place.z)) }
        return DeviceShape(
            corners: cornerBuffer, triangles: triangleBuffer, finishes: finishBuffer,
            tracer: tracer(corners: cornerBuffer, triangles: triangleBuffer, reach: size * 0.3),
            cornerCount: corners.count, indexCount: triangles.count)
    }

    private func buffer<Element>(_ elements: [Element]) -> (any MTLBuffer)? {
        elements.withUnsafeBytes { bytes in
            bytes.baseAddress.flatMap { gpu.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
        }
    }

    /// Makes the shape traceable, then has every corner look around.
    private func tracer(
        corners: any MTLBuffer, triangles: any MTLBuffer, reach: Float
    ) -> (any MTLAccelerationStructure)? {
        guard let openness else { return nil }
        let geometry = MTLAccelerationStructureTriangleGeometryDescriptor()
        geometry.vertexBuffer = corners
        geometry.vertexStride = MemoryLayout<DeviceShape.Corner>.stride
        geometry.vertexFormat = .float3
        geometry.indexBuffer = triangles
        geometry.indexType = .uint32
        geometry.triangleCount = triangles.length / MemoryLayout<UInt32>.stride / 3
        geometry.opaque = true
        let descriptor = MTLPrimitiveAccelerationStructureDescriptor()
        descriptor.geometryDescriptors = [geometry]
        let sizes = gpu.accelerationStructureSizes(descriptor: descriptor)
        guard let structure = gpu.makeAccelerationStructure(size: sizes.accelerationStructureSize),
            let scratch = gpu.makeBuffer(length: max(sizes.buildScratchBufferSize, 1), options: .storageModePrivate),
            let commands = queue.makeCommandBuffer(), let builder = commands.makeAccelerationStructureCommandEncoder()
        else { return nil }
        builder.build(
            accelerationStructure: structure, descriptor: descriptor, scratchBuffer: scratch, scratchBufferOffset: 0)
        builder.endEncoding()

        guard let looking = commands.makeComputeCommandEncoder() else { return nil }
        var reach = reach
        looking.setComputePipelineState(openness)
        looking.setBuffer(corners, offset: 0, index: 0)
        looking.setBytes(&reach, length: MemoryLayout<Float>.stride, index: 1)
        looking.setAccelerationStructure(structure, bufferIndex: 2)
        looking.setBuffer(triangles, offset: 0, index: 3)
        looking.dispatchThreads(
            MTLSize(width: corners.length / MemoryLayout<DeviceShape.Corner>.stride, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: openness.threadExecutionWidth, height: 1, depth: 1))
        looking.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        shareOpenness(corners: corners, triangles: triangles)
        return structure
    }

    /// Corners hidden inside another piece borrow from their neighbours in
    /// view. Left dark, they would show as spikes wherever a triangle reaches
    /// out from under that piece.
    private func shareOpenness(corners: any MTLBuffer, triangles: any MTLBuffer) {
        let cornerCount = corners.length / MemoryLayout<DeviceShape.Corner>.stride
        let corners = corners.contents().bindMemory(to: DeviceShape.Corner.self, capacity: cornerCount)
        let indexCount = triangles.length / MemoryLayout<UInt32>.stride
        let triangles = triangles.contents().bindMemory(to: UInt32.self, capacity: indexCount)
        var sums = [Float](repeating: 0, count: cornerCount)
        var counts = [Float](repeating: 0, count: cornerCount)
        for _ in 0..<3 {
            var lent: [Int] = []
            for start in stride(from: 0, to: indexCount, by: 3) {
                let triangle = (Int(triangles[start]), Int(triangles[start + 1]), Int(triangles[start + 2]))
                let open = SIMD3(corners[triangle.0].open, corners[triangle.1].open, corners[triangle.2].open)
                let isHidden = open .< 0
                guard any(isHidden), !all(isHidden) else { continue }
                let sum = open.replacing(with: 0, where: isHidden).sum()
                let count = SIMD3<Float>(repeating: 1).replacing(with: 0, where: isHidden).sum()
                for (corner, isHidden) in [(triangle.0, isHidden[0]), (triangle.1, isHidden[1]), (triangle.2, isHidden[2])]
                where isHidden {
                    if counts[corner] == 0 { lent.append(corner) }
                    sums[corner] += sum
                    counts[corner] += count
                }
            }
            for corner in lent {
                corners[corner].open = sums[corner] / counts[corner]
                (sums[corner], counts[corner]) = (0, 0)
            }
        }
        for corner in 0..<cornerCount where corners[corner].open < 0 { corners[corner].open = 0 }
    }

    // MARK: Drawing

    /// A texture for the flattened device its shadow is blurred from: small,
    /// because it is only ever seen blurred.
    func shadowTexture(width: Int, height: Int) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: max(width / 2, 1), height: max(height / 2, 1), mipmapped: true)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        return gpu.makeTexture(descriptor: descriptor)
    }

    /// Draws one frame into `pass`, which must clear to transparent.
    func draw(
        _ shape: DeviceShape, _ scene: DeviceScene, shadowTexture: any MTLTexture, into pass: MTLRenderPassDescriptor,
        with commands: any MTLCommandBuffer
    ) {
        var scene = scene

        let flat = MTLRenderPassDescriptor()
        flat.colorAttachments[0].texture = shadowTexture
        flat.colorAttachments[0].loadAction = .clear
        flat.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        flat.colorAttachments[0].storeAction = .store
        if let encoder = commands.makeRenderCommandEncoder(descriptor: flat) {
            encoder.setRenderPipelineState(silhouette)
            encoder.setVertexBuffer(shape.corners, offset: 0, index: 0)
            encoder.setVertexBytes(&scene, length: MemoryLayout<DeviceScene>.stride, index: 1)
            encoder.setVertexBuffer(shape.finishes, offset: 0, index: 2)
            encoder.drawIndexedPrimitives(
                type: .triangle, indexCount: shape.indexCount, indexType: .uint32, indexBuffer: shape.triangles,
                indexBufferOffset: 0)
            encoder.endEncoding()
        }
        if let encoder = commands.makeBlitCommandEncoder() {
            encoder.generateMipmaps(for: shadowTexture)
            encoder.endEncoding()
        }

        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setVertexBytes(&scene, length: MemoryLayout<DeviceScene>.stride, index: 1)
        encoder.setFragmentBytes(&scene, length: MemoryLayout<DeviceScene>.stride, index: 1)
        encoder.setRenderPipelineState(colour)
        encoder.setDepthStencilState(nearest)
        encoder.setVertexBuffer(shape.corners, offset: 0, index: 0)
        encoder.setVertexBuffer(shape.finishes, offset: 0, index: 2)
        encoder.setFragmentBuffer(shape.finishes, offset: 0, index: 2)
        encoder.setFragmentBuffer(shape.corners, offset: 0, index: 3)
        encoder.setFragmentBuffer(shape.triangles, offset: 0, index: 4)
        if let tracer = shape.tracer {
            encoder.setFragmentAccelerationStructure(tracer, bufferIndex: 5)
        }
        encoder.drawIndexedPrimitives(
            type: .triangle, indexCount: shape.indexCount, indexType: .uint32, indexBuffer: shape.triangles,
            indexBufferOffset: 0)

        encoder.setRenderPipelineState(shadow)
        encoder.setDepthStencilState(ignoringDepth)
        encoder.setFragmentTexture(shadowTexture, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    // MARK: Images

    /// One moment as a picture with a transparent background.
    /// - Parameters:
    ///   - size: In points.
    ///   - scale: Pixels per point.
    func image(of model: DeviceModel, pose: DevicePose, size: CGSize, scale: CGFloat, isDark: Bool) -> CGImage? {
        let width = Int((size.width * scale).rounded())
        let height = Int((size.height * scale).rounded())
        guard width > 0, height > 0, let shape = pictureShape(for: model),
            let sampled = attachment(Self.colourFormat, width, height, samples: Self.samples),
            let depth = attachment(Self.depthFormat, width, height, samples: Self.samples),
            let resolved = attachment(Self.colourFormat, width, height, samples: 1),
            let shadowTexture = shadowTexture(width: width, height: height),
            let commands = queue.makeCommandBuffer()
        else { return nil }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = sampled
        pass.colorAttachments[0].resolveTexture = resolved
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        draw(
            shape, DeviceScene(model: model, pose: pose, size: size, isDark: isDark), shadowTexture: shadowTexture,
            into: pass, with: commands)

        let rowBytes = width * 4
        guard let pixels = gpu.makeBuffer(length: rowBytes * height, options: .storageModeShared),
            let copy = commands.makeBlitCommandEncoder()
        else { return nil }
        copy.copy(
            from: resolved, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: width, height: height, depth: 1), to: pixels, destinationOffset: 0,
            destinationBytesPerRow: rowBytes, destinationBytesPerImage: rowBytes * height)
        copy.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()

        guard commands.status == .completed,
            let provider = CGDataProvider(data: Data(bytes: pixels.contents(), count: pixels.length) as CFData),
            let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let layout = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: layout), provider: provider, decode: nil, shouldInterpolate: true,
            intent: .defaultIntent)
    }

    private func pictureShape(for model: DeviceModel) -> DeviceShape? {
        if let shape = pictured.withLock({ $0[model.id] }) { return shape }
        let shape = shape(for: model)
        pictured.withLock { $0[model.id] = shape }
        return shape
    }

    private func attachment(
        _ format: MTLPixelFormat, _ width: Int, _ height: Int, samples: Int
    ) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .private
        if samples > 1 {
            descriptor.textureType = .type2DMultisample
            descriptor.sampleCount = samples
        }
        return gpu.makeTexture(descriptor: descriptor)
    }
}

extension MTLPackedFloat3 {
    fileprivate init(_ vector: SIMD3<Float>) {
        self.init()
        x = vector.x
        y = vector.y
        z = vector.z
    }
}
