import SwiftUI

/// What a device's button is doing, for a stage to show. Keep one beside the
/// thing that hears the button, and tell it what happens.
///
/// ```swift
/// press.tap()     // pressed and let go at once
/// press.hold()    // pressed, and still down
/// press.letGo()
/// ```
public struct DevicePress: Hashable, Sendable {
    /// Presses so far.
    public private(set) var count = 0
    public private(set) var isHeld = false

    public init() {}

    public mutating func tap() {
        count += 1
        isHeld = false
    }

    public mutating func hold() {
        guard !isHeld else { return }
        count += 1
        isHeld = true
    }

    public mutating func letGo() {
        isHeld = false
    }
}

extension EnvironmentValues {
    /// A press for a still to show: from when it goes down to when it is let
    /// go, on the clock of `stillTime`. The two are the same for a quick press.
    @Entry public var stillPress: ClosedRange<TimeInterval>?
}
