import SwiftUI

/// One moment of a stage as a picture, for renders that cannot see Metal.
struct DeviceStill: View {
    let model: DeviceModel
    let isConnected: Bool
    let isHeld: Bool
    /// Seconds after the device was found in this state.
    let time: TimeInterval
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.stillPress) private var stillPress

    private var motion: DeviceMotion {
        var motion = DeviceMotion(isConnected: isConnected, reducesMotion: reducesMotion)
        if let seconds = model.button?.seconds { motion.press.seconds = seconds }
        if let stillPress {
            guard time >= stillPress.lowerBound else { return motion }
            if stillPress.lowerBound == stillPress.upperBound {
                motion.press.tap(at: stillPress.lowerBound)
            } else {
                motion.press.hold(at: stillPress.lowerBound)
                if time >= stillPress.upperBound { motion.press.letGo(at: stillPress.upperBound) }
            }
        } else {
            motion.press.settle(isHeld: isHeld)
        }
        return motion
    }

    var body: some View {
        let motion = motion
        Canvas { context, size in
            let scale = context.environment.displayScale
            let image = DeviceRenderer.shared?.image(
                of: model, pose: motion.pose(at: time), size: size, scale: scale,
                isDark: context.environment.colorScheme == .dark)
            if let image {
                context.draw(Image(decorative: image, scale: scale), in: CGRect(origin: .zero, size: size))
            }
        }
    }
}
