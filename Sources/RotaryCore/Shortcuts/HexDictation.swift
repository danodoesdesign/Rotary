import AppKit
import OSLog

/// Toggle once for a tap. For a hold or matched pair, use distinct commands
/// so releasing after Hex ended dictation cannot start another recording.
@MainActor
package final class HexDictation {
    enum Command: String { case start, stop, toggle }
    private var holding = false
    private static let fn = KeyChord(flags: .maskSecondaryFn, key: nil)
    nonisolated private static let app = URL(filePath: "/Applications/Hex.app", directoryHint: .isDirectory)
    private let matches: () -> Bool
    private let send: @Sendable (Command) -> Bool
    private let queue = DispatchQueue(label: "org.example.review.Rotary.hex", qos: .userInitiated)

    package convenience init() {
        self.init(matches: {
            guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: "anomaly.hex").first,
                running.bundleURL?.standardizedFileURL == Self.app,
                let version = Bundle(url: Self.app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                version.compare("3.9.1", options: .numeric) != .orderedAscending
            else { return false }
            let file = URL.applicationSupportDirectory.appending(path: "hex/settings.json")
            guard let data = try? Data(contentsOf: file) else { return false }
            return Self.usesFnToggle(data)
        }, send: Self.run)
    }

    init(matches: @escaping () -> Bool, send: @escaping @Sendable (Command) -> Bool) {
        self.matches = matches
        self.send = send
    }

    static func usesFnToggle(_ data: Data) -> Bool {
        struct Settings: Decodable {
            struct Shortcut: Decodable {
                let keys: [[String: String]]
            }
            let dictation_hotkey: Shortcut
            let shortcut_mode: String
            let double_tap_only: Bool?
        }
        guard let settings = try? JSONDecoder().decode(Settings.self, from: data) else { return false }
        return settings.shortcut_mode == "toggle" && settings.double_tap_only != true
            && settings.dictation_hotkey.keys == [["modifier": "fn"]]
    }

    /// Returns the matching end action. Queue both in order, even if the user
    /// lets go before start replies. Don't finish somebody else's recording.
    func begin(_ action: HoldToTalk.Action) -> (() -> Void)? {
        let tap = action == .press(start: Self.fn, end: nil)
        guard tap || action == .hold(Self.fn) || action == .press(start: Self.fn, end: Self.fn),
            matches() else { return nil }
        // A second device cannot toggle off a dictation owned by a hold.
        guard !holding else { return {} }
        if tap {
            queue.async { [send] in _ = send(.toggle) }
            return {}
        }
        holding = true
        let owned = OSAllocatedUnfairLock(initialState: false)
        queue.async { [send] in
            let changed = send(.start)
            owned.withLock { $0 = changed }
        }
        return { [weak self, queue, send] in
            self?.holding = false
            queue.async {
                if owned.withLock({ $0 }) { _ = send(.stop) }
            }
        }
    }

    package func finish() { queue.sync {} }

    /// Only request the command acknowledgement. Hex handles the paste.
    nonisolated private static func run(_ command: Command) -> Bool {
        struct Reply: Decodable { let changed: Bool }
        let logger = Logger(subsystem: "org.example.review.Rotary", category: "hex")
        let process = Process()
        process.executableURL = app.appending(path: "Contents/MacOS/hex")
        process.arguments = ["dictation", command.rawValue, "--json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do {
            try process.run()
            if done.wait(timeout: .now() + 2) == .timedOut {
                process.terminate()
            } else if process.terminationStatus == 0 {
                let data = try pipe.fileHandleForReading.readToEnd() ?? Data()
                let changed = try JSONDecoder().decode(Reply.self, from: data).changed
                logger.notice("Hex \(command.rawValue, privacy: .public), changed \(changed, privacy: .public)")
                return changed
            }
        } catch {
            // Only report the command, never the contents of a reply.
        }
        // A toggle here could undo a command that succeeded but lost its reply.
        logger.error("Hex did not confirm dictation \(command.rawValue, privacy: .public)")
        return false
    }
}
