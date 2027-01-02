import AppKit
import ApplicationServices

/// Presses keys for the user. `KeyPresser` is the real one.
@MainActor
public protocol KeyPressing: AnyObject {
    /// Whether macOS lets Rotary press keys.
    var isAllowed: Bool { get }
    /// A remote tap must never release any key held by the wired device.
    var held: KeyChord? { get }
    /// Shows where to allow it.
    func askForPermission()
    /// Holds the keys down until `release`.
    func press(_ chord: KeyChord)
    func release()
    func tap(_ chord: KeyChord)
    /// Waits until everything asked for has been pressed and let go of.
    func finish()
}

extension KeyPressing {
    public var held: KeyChord? { nil }
    public func finish() {}
}

/// Presses keys as the keyboard would, for every app to see.
///
/// A key that stays down when Rotary is gone would make the Mac unusable, so
/// while one is held a helper stands by to let go of it (see `KeyGuard`).
@MainActor
public final class KeyPresser: KeyPressing {
    public private(set) var held: KeyChord?
    private let guardian = KeyGuard()
    /// Taps take a moment, which the main thread can't spare.
    private let taps = DispatchQueue(label: "org.example.review.Rotary.keys", qos: .userInteractive)
    private let ask: () -> Void
    private let open: (URL) -> Void

    /// System Settings > Privacy & Security > Accessibility, which newer
    /// versions of macOS call System & App Protection Override.
    static let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")

    public convenience init() {
        self.init(
            // The constant itself is not safe to use from Swift 6.
            ask: { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) },
            open: { NSWorkspace.shared.open($0) })
    }

    /// For tests, which must not ask for anything.
    init(ask: @escaping () -> Void, open: @escaping (URL) -> Void) {
        self.ask = ask
        self.open = open
    }

    public var isAllowed: Bool { AXIsProcessTrusted() }

    public func askForPermission() {
        // macOS asks once. After a no, or a question that was closed, asking
        // again does nothing at all, so the page is opened here as well.
        ask()
        Self.settings.map(open)
    }

    public func press(_ chord: KeyChord) {
        release()
        finish()
        // No helper, no holding.
        guard guardian.watch(chord) else { return }
        held = chord
        Self.post(chord.presses, isDown: true)
    }

    public func release() {
        guard let held else { return }
        self.held = nil
        Self.post(held.releases, isDown: false)
        guardian.stopWatching()
    }

    public func tap(_ chord: KeyChord) {
        if let held, chord.overlaps(held) { return }
        taps.async {
            Self.post(chord.presses, isDown: true)
            // Some apps miss a key that is up again at once.
            usleep(20_000)
            Self.post(chord.releases, isDown: false)
        }
    }

    public func finish() { taps.sync {} }

    nonisolated static func post(_ events: [(code: UInt16, flags: CGEventFlags)], isDown: Bool) {
        let source = CGEventSource(stateID: .hidSystemState)
        for (code, flags) in events {
            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: isDown)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }
}
