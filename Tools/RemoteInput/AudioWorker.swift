import Foundation
import Darwin
import OSLog

private let micLog = Logger(subsystem: "org.example.review.Rotary", category: "remoteMic")

// One unprivileged worker while the microphone is enabled. The native tap mutes only this process,
// leaving Rotary's radio sounds and all other apps alone.
// The app owns stdin. EOF closes the input, even if the app crashes.
private func send(_ status: VoiceStatus) -> Bool {
    var byte = status.rawValue
    return write(STDOUT_FILENO, &byte, 1) == 1
}

private func nextByte(timeout: Int32) -> UInt8? {
    var poller = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
    var byte: UInt8 = 0
    while true {
        let result = poll(&poller, 1, timeout)
        if result < 0 && errno == EINTR { continue }
        if result == 0 && timeout == 5000 && input_available() == 1 { continue }
        guard result > 0, read(STDIN_FILENO, &byte, 1) == 1 else { return nil }
        return byte
    }
}

private func readFrame() -> [UInt8]? {
    var frame = [UInt8](repeating: 0, count: 82)
    frame[0] = VoiceCommand.frame.rawValue
    var offset = 1
    while offset < frame.count {
        let n = frame.withUnsafeMutableBytes { read(STDIN_FILENO, $0.baseAddress!.advanced(by: offset), 82-offset) }
        guard n > 0 else { return nil }
        offset += n
    }
    return frame
}

private let now = { ProcessInfo.processInfo.systemUptime }

private final class Hold {
    let decoder = SpeexStream()
    var count = 0
    var failure: VoiceStatus? {
        didSet {
            if let failure {
                micLog.notice("worker failure=\(String(describing: failure), privacy: .public) frames=\(self.count, privacy: .public)")
            }
        }
    }

    init() {
        if input_resume() != 0 { failure = .inputFailed }
    }

    func accept(_ frame: [UInt8]) {
        guard failure == nil else { return }
        guard let samples = decoder?.decode(frame) else { failure = .decodeFailed; return }
        guard input_write(samples, 320) == 0 else {
            micLog.notice("driver write failed")
            failure = .deviceLost
            return
        }
        count += 1
        if count == 1 { micLog.notice("first driver write") }
    }

    func end(commit: Bool) -> VoiceStatus {
        if let failure { return failure }
        guard commit else { return .cancelled }
        guard count > 0 else { return .tooShort }
        let limit = now() + 4
        while input_pending() > 0 && now() < limit { usleep(5000) }
        guard input_pending() == 0 else { return .deviceLost }
        return .finished
    }
}

@main enum AudioWorker {
    static func run() -> Int32 {
        signal(SIGPIPE, SIG_IGN)
        guard input_open() == 0 else { return 5 }
        defer { input_close() }
        guard input_silence() == 0 else { return 5 }
        guard send(input_uses_driver() == 1 ? .driverReady : .ready) else { return 0 }
        while let byte = nextByte(timeout: 5000) {
            guard let command = VoiceCommand(rawValue: byte), command == .microphone else { return 2 }
            let session = Hold()
            if let issue = session.failure {
                micLog.notice("worker start failure=\(String(describing: issue), privacy: .public)")
            }
            var ending: VoiceCommand?
            while let tag = nextByte(timeout: 6500), let item = VoiceCommand(rawValue: tag) {
                if item == .finish || item == .cancel { ending = item; break }
                guard item == .frame, let data = readFrame() else { break }
                session.accept(data)
            }
            if ending == nil { micLog.notice("worker pipe closed, invalid or timed out") }
            let status = session.end(commit: ending == .finish)
            micLog.notice("worker end=\(String(describing: status), privacy: .public) frames=\(session.count, privacy: .public)")
            guard input_silence() == 0 else { return 5 }
            guard ending != nil, send(status) else { return 2 }
        }
        return input_available() == 1 ? 0 : 5
    }
    static func main() { exit(run()) }
}
