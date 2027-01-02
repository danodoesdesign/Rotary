import RotaryCore

/// The sound devices the Mac had gained by the end of a step.
struct TingTestSighting: Codable, Equatable, Sendable {
    var step: String
    var title: String
    var side: TingTestStep.Side?
    var devices: [AudioDevice]

    /// The devices without the parts that change with every plug-in.
    var descriptions: [AudioDevice] {
        devices.map { device in
            var device = device
            device.object = 0
            device.uid = ""
            return device
        }
    }
}
