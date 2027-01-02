import Foundation

/// The two halves of the Mac's sound.
public enum SoundSide: String, Codable, CaseIterable, Sendable {
    case input, output
}

/// Which devices the Mac uses for sound. `CoreAudioSoundSelection` is the real
/// one. Devices go by their unique identifiers here, for names can be shared.
@MainActor
public protocol SoundSelecting: AnyObject {
    func devices() -> [AudioDevice]
    func current(_ side: SoundSide) -> String?
    /// - Returns: `false` if macOS refused.
    func select(_ identifier: String, for side: SoundSide) -> Bool
    /// Calls `onChange` when either choice or the list of devices has changed.
    func startObserving(_ onChange: @escaping @MainActor () -> Void)
    func stopObserving()
}

/// The Mac's own choices, by way of `SoundSystem`.
@MainActor
public final class CoreAudioSoundSelection: SoundSelecting {
    private let system: SoundSystem
    private var observation: SoundSystem.Observation?

    public init(_ system: SoundSystem = .shared) {
        self.system = system
    }

    public func devices() -> [AudioDevice] { system.devices }
    public func current(_ side: SoundSide) -> String? { system.current(side) }
    public func select(_ identifier: String, for side: SoundSide) -> Bool { system.select(identifier, for: side) }
    public func startObserving(_ onChange: @escaping @MainActor () -> Void) { observation = system.observe(onChange) }
    public func stopObserving() { observation = nil }
}
