import Metal
import simd

/// A device ready to draw: every part in one set of buffers, with how much of
/// the room each corner can see worked out in advance.
///
/// Tens of megabytes, so it lasts only for as long as somebody is showing it.
///
/// Safe to share between threads, though Metal does not mark its buffers so:
/// nothing writes to them once the shape is built.
final class DeviceShape: @unchecked Sendable {
    let corners: any MTLBuffer
    let triangles: any MTLBuffer
    let finishes: any MTLBuffer
    /// What mirror rays are traced against, where the GPU can.
    let tracer: (any MTLAccelerationStructure)?
    let cornerCount: Int
    let indexCount: Int

    init(
        corners: any MTLBuffer, triangles: any MTLBuffer, finishes: any MTLBuffer,
        tracer: (any MTLAccelerationStructure)?, cornerCount: Int, indexCount: Int
    ) {
        self.corners = corners
        self.triangles = triangles
        self.finishes = finishes
        self.tracer = tracer
        self.cornerCount = cornerCount
        self.indexCount = indexCount
    }

    /// Field for field the `Corner` in `DeviceShader`.
    struct Corner {
        var place: MTLPackedFloat3
        var normal: MTLPackedFloat3
        var open: Float = 1
        var finish: UInt32
    }

    /// Field for field the `Finish` in `DeviceShader`.
    struct Finish {
        var colour: MTLPackedFloat3
        var roughness: Float
        var metal: Float
        var glow: Float
        /// 1 for the button, which moves when it is pressed.
        var isPressed: Float
        var unused: Float = 0
    }
}
