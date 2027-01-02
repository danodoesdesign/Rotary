import Foundation
import MachO
import SystemConfiguration
import OSLog

private let micLog = Logger(subsystem: "org.example.review.Rotary", category: "remoteMic")

// A local build seals the Apple runtime into the helper's signed Mach-O.
// Only materialize the fixed resource list inside a private, root-owned directory.
final class Runtime {
    let directory: URL
    var tool: URL { directory.appendingPathComponent("Resources/packetlogger") }
    init() throws {
        let fm = FileManager.default
        let parent = geteuid() == 0 ? URL(fileURLWithPath: "/private/var/run") : fm.temporaryDirectory
        directory = parent.appendingPathComponent("Rotary-" + UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            guard let header = _dyld_get_image_header(0) else { throw CocoaError(.fileReadUnknown) }
            for (section, relative) in assets {
                var size: UInt = 0
                let ptr = UnsafeRawPointer(header).assumingMemoryBound(to: mach_header_64.self)
                guard let base = getsectiondata(ptr, "__TEXT", section, &size), size > 0 else { throw CocoaError(.fileReadCorruptFile) }
                let file = directory.appendingPathComponent(relative)
                try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(bytes: base, count: Int(size)).write(to: file, options: .withoutOverwriting)
                try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: file.path)
            }
            let fw = directory.appendingPathComponent("Frameworks/PacketDecoder.framework")
            for (path, target) in [("Versions/Current","A"),("PacketDecoder","Versions/Current/PacketDecoder"),("Resources","Versions/Current/Resources")] {
                try fm.createSymbolicLink(atPath: fw.appendingPathComponent(path).path, withDestinationPath: target)
            }
            for (url, requirement) in [(tool, "anchor apple and identifier \"com.apple.packetlogger\""),(fw,"anchor apple")] {
                let verify = Process()
                verify.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
                verify.arguments = ["--verify", "--strict", "-R=" + requirement, url.path]
                verify.environment = [:]
                try verify.run()
                verify.waitUntilExit()
                guard verify.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
            }
        } catch {
            try? fm.removeItem(at: directory)
            throw error
        }
    }
    deinit { try? FileManager.default.removeItem(at: directory) }
}

// All state and timeouts are serialized. No arbitrary commands, files or raw
// diagnostic output can be requested by the client.
private let gate = DispatchQueue(label: "Rotary.capture")
private var active: Session?
private var runtime: Runtime?
private var idleToken = UUID()
private func idleExit() {
    let token = UUID()
    idleToken = token
    gate.asyncAfter(deadline: .now()+90) {
        if active == nil && idleToken == token {
            runtime = nil
            exit(0)
        }
    }
}

private final class Session: NSObject, VoiceCapture {
    weak var connection: NSXPCConnection?
    var child: Process?
    var parser = VoiceRecordReader()
    var readEnd: FileHandle?
    var stopped = false
    private var sawData = false
    private enum End: String {
        case stop, clientGone, toolExit, streamClosed, invalidRecord, consoleChanged, noFrames, stalled
    }
    // Only accessed on gate. Either the first data or the fallback can
    // complete startup, never both. A release also resolves a pending reply.
    private var pendingStart: ((Bool) -> Void)?
    private func completeStart() {
        guard let reply = pendingStart else { return }
        pendingStart = nil
        let ready = !stopped && active === self && child?.isRunning == true
        micLog.notice("start reply ready=\(ready, privacy: .public) sawData=\(self.sawData, privacy: .public)")
        reply(ready)
    }
    var current: Bool {
        var uid: uid_t = 0
        guard SCDynamicStoreCopyConsoleUser(nil, &uid, nil) != nil, uid >= 501 else { return false }
        return connection?.effectiveUserIdentifier == uid
    }
    var receiver: VoiceReceiver? {
        connection?.remoteObjectProxyWithErrorHandler { [weak self] _ in self?.clientGone() } as? VoiceReceiver
    }
    func check(_ reply: @escaping (Bool) -> Void) {
        gate.async {
            guard self.current, !self.stopped else {reply(false); return}
            if runtime == nil {runtime = try? Runtime()}
            idleExit()
            reply(runtime != nil)
        }
    }
    func start(_ reply: @escaping (Bool) -> Void) {
        gate.async { [self] in
            guard self.current, !self.stopped, active == nil else {
                micLog.notice("helper busy or unavailable")
                reply(false);return
            }
            if runtime == nil { runtime = try? Runtime() }
            guard let runtime else {micLog.notice("runtime unavailable");reply(false);return}
            let p = Process(), pipe = Pipe()
            p.executableURL = runtime.tool
            p.arguments = ["convert","-o","/dev/fd/1"]
            p.environment = ["PATH":"/usr/bin:/bin"]
            p.standardInput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            p.standardOutput = pipe
            p.terminationHandler = { [weak self] _ in gate.async { [weak self] in self?.close(.toolExit) } }
            do { try p.run() } catch {micLog.notice("tool launch failed");reply(false);return}
            micLog.notice("tool launched")
            self.child = p
            self.readEnd = pipe.fileHandleForReading
            active = self
            self.pendingStart = reply
            self.readEnd?.readabilityHandler = { [weak self] h in
                let data = h.availableData
                gate.async { [weak self] in
                    guard let self, active === self else {return}
                    guard !data.isEmpty else { self.close(.streamClosed);return }
                    if !self.sawData {
                        self.sawData = true
                        micLog.notice("first tool data")
                    }
                    let previous = self.parser.reports.requestCount
                    let valid = self.parser.feed(data, receive: { [weak self] frame in
                        self?.receiver?.frame(frame)
                    })
                    let requests = self.parser.reports.requestCount
                    if requests != previous {
                        micLog.notice("observed mic requests=\(requests, privacy: .public)")
                    }
                    guard valid else { self.close(.invalidRecord);return }
                    self.completeStart()
                }
            }
            gate.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.completeStart() }
            self.monitorStream()
        }
    }
    // Silence is still a stream of reports. End only if the transport stalls,
    // the signed client goes away, or this is no longer its console session.
    private func monitorStream(missed: Bool = false) {
        let previous = parser.reports.complete
        gate.asyncAfter(deadline: .now() + (previous == 0 ? 3 : 1)) { [weak self] in
            guard let self, active === self else { return }
            guard self.current else { self.close(.consoleChanged); return }
            if self.parser.reports.complete == previous {
                // After the first frame allow one more interval for an
                // in-place retry. Button-up still calls stop immediately.
                if previous > 0 && !missed {
                    self.monitorStream(missed: true)
                } else {
                    self.close(previous > 0 ? .stalled : .noFrames)
                }
                return
            }
            self.monitorStream()
        }
    }
    func stop() { gate.async { self.close(.stop) } }
    func clientGone() { gate.async { self.close(.clientGone) } }
    private func close(_ reason: End) {
        guard !stopped else {return}
        stopped = true
        completeStart()
        guard active === self else {return}
        active = nil
        readEnd?.readabilityHandler = nil
        if let child, child.isRunning {
            child.interrupt()
            for _ in 0..<20 where child.isRunning { usleep(10000) }
            if child.isRunning { child.terminate() }
        }
        try? readEnd?.close()
        let stats = parser.reports
        // Preserve the existing completion rules, including partial dictation
        // after a stall. The reason distinguishes that path from button-up.
        let normal = reason == .stop || reason == .clientGone || reason == .stalled
        let accepted = normal && !stats.failed && stats.complete >= 5 && stats.complete*10 >= 9*stats.received
        micLog.notice("capture end=\(reason.rawValue, privacy: .public) requests=\(stats.requestCount, privacy: .public) gateOpen=\(stats.acknowledged, privacy: .public) complete=\(stats.complete, privacy: .public) received=\(stats.received, privacy: .public) accepted=\(accepted, privacy: .public)")
        receiver?.finished(accepted)
        parser = VoiceRecordReader()
        idleExit()
    }
}

final class Listener: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection c: NSXPCConnection) -> Bool {
        let session = Session()
        session.connection = c
        guard session.current else {return false}
        c.exportedInterface = NSXPCInterface(with: VoiceCapture.self)
        c.remoteObjectInterface = NSXPCInterface(with: VoiceReceiver.self)
        c.exportedObject = session
        c.invalidationHandler = { session.clientGone() }
        c.interruptionHandler = { session.clientGone() }
        c.resume()
        return true
    }
}

@main enum Daemon {
    static func main() throws {
        if CommandLine.arguments == [CommandLine.arguments[0],"--verify"], geteuid() != 0 {
            let test = try Runtime()
            print("Verified Apple runtime", FileManager.default.isExecutableFile(atPath:test.tool.path))
            return
        }
        guard geteuid() == 0, let requirement = VoiceService.requirement(for:"org.example.review.Rotary") else {exit(1)}
        let listener = NSXPCListener(machServiceName: VoiceService.name)
        let delegate = Listener()
        listener.delegate = delegate
        listener.setConnectionCodeSigningRequirement(requirement)
        listener.resume()
        gate.async {idleExit()}
        withExtendedLifetime((delegate, listener)) {dispatchMain()}
    }
}
