import Foundation

/// Lets go of held keys if Rotary can't: a second copy of the app that does
/// nothing but listen to the first.
///
/// While keys are down Rotary tells it so every half second. If that stops
/// because Rotary hangs, or the pipe closes because it crashed or was forced
/// to quit, the helper lets go of them.
@MainActor
public final class KeyGuard {
    /// Starts the app as the helper.
    nonisolated static let argument = "--let-go-of-keys"
    /// How long the helper waits for a sign of life.
    nonisolated static let patience: TimeInterval = 2

    private var pipe: Pipe?
    private var helper: Process?
    private var beat: Timer?

    init() {}

    /// Runs the helper instead of the app, if that is what this process was
    /// started for. Call it before anything else.
    /// - Returns: Whether it was, in which case there is nothing left to do.
    public nonisolated static func runIfAsked() -> Bool {
        guard CommandLine.arguments.contains(argument) else { return false }
        // Rotary quitting in a terminal must not take the helper with it.
        signal(SIGINT, SIG_IGN)
        listen(on: STDIN_FILENO) {
            KeyPresser.post($0.releases, isDown: false)
            // Events are lost if the process that posted them is gone at once.
            usleep(200_000)
        }
        return true
    }

    /// - Returns: Whether the helper is there and knows about these keys.
    func watch(_ chord: KeyChord) -> Bool {
        guard startHelper(), tell("down \(chord.line)") else { return false }
        beat?.invalidate()
        let beat = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.tell("held") }
        }
        RunLoop.main.add(beat, forMode: .common)
        self.beat = beat
        return true
    }

    func stopWatching() {
        beat?.invalidate()
        beat = nil
        _ = tell("up")
    }

    private func startHelper() -> Bool {
        if helper?.isRunning == true { return true }
        guard let app = Bundle.main.executableURL else { return false }
        let (helper, pipe) = (Process(), Pipe())
        helper.executableURL = app
        helper.arguments = [Self.argument]
        helper.standardInput = pipe
        // Writing to a helper that has gone is an error, not the end of Rotary.
        _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        guard (try? helper.run()) != nil else { return false }
        self.helper = helper
        self.pipe = pipe
        return true
    }

    private func tell(_ line: String) -> Bool {
        guard let pipe else { return false }
        return (try? pipe.fileHandleForWriting.write(contentsOf: Data("\(line)\n".utf8))) != nil
    }

    // MARK: In the helper

    /// Follows what the app says until it says no more.
    /// - Parameter letGo: Called with keys the app has left down.
    nonisolated static func listen(
        on input: Int32, patience: TimeInterval = KeyGuard.patience, letGo: (KeyChord) -> Void
    ) {
        var held: KeyChord?
        var unread = ""
        var bytes = [UInt8](repeating: 0, count: 1024)
        while true {
            var waiting = pollfd(fd: input, events: Int16(POLLIN), revents: 0)
            let ready = poll(&waiting, 1, held == nil ? -1 : Int32(patience * 1000))
            if ready < 0, errno == EINTR { continue }
            let count = ready > 0 ? read(input, &bytes, bytes.count) : 0
            guard count > 0 else {
                if let held { letGo(held) }
                held = nil
                // It only hangs, so it may yet come back.
                if ready == 0 { continue }
                return
            }
            unread += String(decoding: bytes.prefix(count), as: UTF8.self)
            while let end = unread.firstIndex(of: "\n") {
                let line = unread[..<end]
                if line.hasPrefix("down ") { held = KeyChord(line: line.dropFirst(5)) }
                if line == "up" { held = nil }
                unread.removeSubrange(...end)
            }
        }
    }
}
