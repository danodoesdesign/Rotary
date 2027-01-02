import BarKit
import SwiftUI

/// A device in three dimensions: a still ghost until it is connected, then the
/// thing itself, turning solid from its cable up, lifting off the page and
/// twirling into a slow turn. Unplugged, it settles back into the ghost.
///
/// ```swift
/// GridSection {
///     DeviceStage(.puck, isConnected: model.isConnected)
/// }
/// ```
///
/// Tell it about presses of the device's button, and it gives way to them, as
/// the model's `DeviceButton` says. A quick press knocks it, and a held one
/// keeps it pushed in until it is let go.
///
/// It draws only while it can be seen and is changing, so a ghost, a covered
/// window or a closed menu costs nothing, and the device is let go of until it
/// is seen again. Set `devicesRest` in the environment
/// to have it stop turning too. A device that connected while the menu was closed makes
/// its entrance when the menu next opens. With Reduce Motion the two states
/// fade into each other and nothing moves, so show a press in some other way
/// as well.
public struct DeviceStage: View {
    private let model: DeviceModel
    private let isConnected: Bool
    private let press: DevicePress
    @Environment(\.stillTime) private var stillTime

    public init(_ model: DeviceModel, isConnected: Bool, press: DevicePress = DevicePress()) {
        self.press = press
        self.model = model
        self.isConnected = isConnected
    }

    public var body: some View {
        Group {
            if let stillTime {
                DeviceStill(model: model, isConnected: isConnected, isHeld: press.isHeld, time: stillTime)
            } else {
                DeviceCanvas(model: model, isConnected: isConnected, press: press)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: model.name))
        .accessibilityValue(Text(verbatim: isConnected ? "Connected" : "Not connected"))
        .accessibilityAddTraits(.isImage)
    }

    /// Compiles the shaders in the background, so that the first menu to show
    /// a device doesn't wait for them. Call it once at launch. The device itself
    /// is only built when it can be seen.
    public static func prepare() {
        Task.detached(priority: .utility) { _ = DeviceRenderer.shared }
    }
}
