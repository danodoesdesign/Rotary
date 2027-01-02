import Foundation
import Observation
import ServiceManagement
import RotaryCore
import OSLog

// The system log supplies the timestamps. Never log buffers, device IDs or text.
private let micLog = Logger(subsystem: "org.example.review.Rotary", category: "remoteMic")

@MainActor package protocol VoiceHolding: AnyObject {
    var switchInputWhileHeld: Bool { get set }
    func publish(_ enabled: Bool)
    func remoteConnected()
    var isStreaming: Bool { get }
    func press(shortcut: (@MainActor (Bool) -> Void)?, request: @escaping @MainActor () -> Bool)
    func release()
    func cancel()
}

private final class Delivery: NSObject, VoiceReceiver, @unchecked Sendable {
    let send: @MainActor @Sendable (Data?) -> Void
    init(_ send: @escaping @MainActor @Sendable (Data?) -> Void) { self.send=send }
    func frame(_ report: Data) { DispatchQueue.main.async { self.send(report) } }
    func finished(_ success: Bool) { DispatchQueue.main.async { self.send(success ? Data() : nil) } }
}

@Observable @MainActor package final class RemoteVoice: VoiceHolding {
    private static var service: SMAppService { .daemon(plistName: VoiceService.name+".plist") }
    var message = ""
    var approved = false
    var registered = false
    var profile = false
    private var generation = 0
    private var requesting = false
    private var awaitingStart = false
    private var connection: NSXPCConnection?
    private var published = false
    package var switchInputWhileHeld = false {
        didSet { if !switchInputWhileHeld { restoreInput() } }
    }
    private let sound: SoundSystem
    private var switchingInput = false
    private(set) var routingIssue: String?

    package init(sound: SoundSystem = .shared) { self.sound = sound }

    private var shortcut: (@MainActor (Bool) -> Void)?
    private var shortcutDown = false
    private var routeReady = false

    private func startShortcutIfReady() {
        guard requesting, routeReady, !awaitingStart, !shortcutDown, let shortcut else { return }
        shortcutDown = true
        shortcut(true)
    }

    private func endShortcut() {
        let notify = shortcut
        shortcut = nil
        shortcutDown = false
        routeReady = false
        notify?(false)
    }

    private func routeInput() {
        routingIssue = nil
        routeReady = !switchInputWhileHeld
        guard switchInputWhileHeld else { return }
        guard inputReady, hasSystemInput else {
            if shortcut != nil {
                fail("The system microphone can’t switch. Check microphone setup.")
            }
            return
        }
        switchingInput = true
        let token = generation
        sound.remoteInputHeld(true, onReady: { [weak self] in
            guard let self, self.generation == token, self.switchingInput else { return }
            self.routeReady = true
            self.startShortcutIfReady()
        }, onFailure: { [weak self] in
            guard let self, self.generation == token, self.switchingInput else { return }
            self.fail("Couldn’t switch the Mac’s microphone. Check Sound → Input.")
        })
    }

    private func restoreInput() {
        guard switchingInput else { return }
        switchingInput = false
        sound.remoteInputHeld(false) { [weak self] in
            self?.routingIssue = "Couldn’t restore the previous mic. Check Sound → Input."
        }
    }
    private(set) var inputReady = false
    private(set) var hasSystemInput = false
    private var streaming = false
    private var finishing = false
    private var replies: Pipe?
    private var retry: Task<Void, Never>?
    private var retries = 0
    private var warming: NSXPCConnection?
    private var pipe: Pipe?
    private var process: Process?
    private var frames = 0
    private var retryRequest: Task<Void, Never>?
    private var lastFrame = ContinuousClock.now
    package var isStreaming: Bool { requesting }
    private var watchdog: Task<Void,Never>?
    private var profileTask: Task<Void,Never>?
    static var packaged: Bool {
        Bundle.main.url(forAuxiliaryExecutable:"RotaryVoice") != nil
    }

    package static func checkHelper() -> Int32 {
        guard packaged, let rule=VoiceService.requirement(for:VoiceService.name) else { return 2 }
        print("Microphone service",String(describing:service.status),service.status.rawValue)
        guard service.status == .enabled else { return 3 }
        let c=NSXPCConnection(machServiceName:VoiceService.name,options:.privileged)
        c.setCodeSigningRequirement(rule)
        c.remoteObjectInterface=NSXPCInterface(with:VoiceCapture.self)
        c.resume()
        let semaphore=DispatchSemaphore(value:0)
        let remote=c.remoteObjectProxyWithErrorHandler { @Sendable _ in print("No helper reply") } as? VoiceCapture
        remote?.check { @Sendable ok in if ok {semaphore.signal()} }
        let checked=semaphore.wait(timeout:.now()+6) == .success
        c.invalidate()
        print("Helper verified without capture",checked)
        return checked ? 0 : 4
    }

    package static func installForRotary() -> Int32 {
        guard packaged, Bundle.main.bundlePath == "/Applications/Rotary.app" else {return 2}
        let registered = register()
        print("Microphone service status", service.status.rawValue)
        return registered ? 0 : 1
    }

    static func register() -> Bool {
        let daemon=service
        do {
            if daemon.status == .notRegistered || daemon.status == .notFound {
                try daemon.register()
            }
            if daemon.status == .requiresApproval {SMAppService.openSystemSettingsLoginItems()}
            return daemon.status == .enabled || daemon.status == .requiresApproval
        } catch {print("Service registration",error.localizedDescription);return false}
    }

    func setup() {
        if !Self.register() { message="Couldn’t register the helper." }
        refresh()
    }
    func remove() {
        cancel()
        Task {
            do { try await Self.service.unregister(); message="" }
            catch { message="Couldn’t remove the helper." }
            refresh()
        }
    }
    package func publish(_ enabled: Bool) {
        if !enabled { cancel() }
        published = enabled
        if enabled {
            prepare()
        } else {
            retry?.cancel()
            warming?.invalidate()
            warming = nil
            try? pipe?.fileHandleForWriting.close()
            pipe = nil
            inputReady = false
        }
    }

    // Ask the signed helper to verify its tools on wake. This call cannot
    // start PacketLogger or request any audio.
    package func remoteConnected() {
        guard published, Self.service.status == .enabled,
              let rule = VoiceService.requirement(for: VoiceService.name) else { return }
        warming?.invalidate()
        let c = NSXPCConnection(machServiceName: VoiceService.name, options: .privileged)
        warming = c
        c.setCodeSigningRequirement(rule)
        c.remoteObjectInterface = NSXPCInterface(with: VoiceCapture.self)
        c.resume()
        let id = ObjectIdentifier(c)
        let done: @Sendable () -> Void = { [weak self] in
            DispatchQueue.main.async {
                guard let self, let current = self.warming, ObjectIdentifier(current) == id else { return }
                current.invalidate()
                self.warming = nil
            }
        }
        let proxy = c.remoteObjectProxyWithErrorHandler { @Sendable _ in done() } as? VoiceCapture
        proxy?.check { @Sendable _ in done() }
    }

    func refresh() {
        if published, process == nil { retries = 0; prepare() }
        approved=Self.service.status == .enabled
        registered=approved || Self.service.status == .requiresApproval
        profileTask?.cancel()
        profileTask=Task {
            let present=await Task.detached(priority:.utility) {
                let p=Process(), out=Pipe()
                p.executableURL=URL(fileURLWithPath:"/usr/sbin/system_profiler")
                p.arguments=["SPConfigurationProfileDataType","-json"]
                p.standardOutput=out
                p.standardError=FileHandle.nullDevice
                do {try p.run()} catch {return false}
                let bytes=out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                return p.terminationStatus==0 && bytes.range(of:Data("com.apple.bluetooth.logging".utf8)) != nil
            }.value
            if !Task.isCancelled { profile=present }
        }
    }
    package func press(shortcut: (@MainActor (Bool) -> Void)?, request: @escaping @MainActor () -> Bool) {
        guard connection == nil, !finishing, !streaming, published else {
            micLog.notice("press unavailable or previous hold unfinished")
            return
        }
        guard inputReady else { micLog.notice("press input pending"); prepare(); message = "Waiting for the macOS input…"; return }
        guard Self.service.status == .enabled, profile,
              let requirement=VoiceService.requirement(for:VoiceService.name) else {
            micLog.notice("press helper or profile unavailable")
            message="Check helper approval and the Bluetooth profile."
            refresh()
            return
        }
        let c = NSXPCConnection(machServiceName: VoiceService.name, options: .privileged)
        c.setCodeSigningRequirement(requirement)
        guard send(Data([VoiceCommand.microphone.rawValue])) else {
            micLog.notice("press worker pipe unavailable")
            return
        }
        streaming = true
        begin(c, shortcut: shortcut, request: request)
    }

    // XPC invokes replies and errors on its own queue. Sendable callbacks
    // must enter the main actor before reading or changing the current hold.
    func begin(_ c: NSXPCConnection, shortcut: (@MainActor (Bool) -> Void)? = nil,
               request: @escaping @MainActor () -> Bool) {
        generation &+= 1
        let token = generation
        requesting = true
        micLog.notice("hold start")
        awaitingStart = true
        self.shortcut = shortcut
        frames = 0
        message = "Starting remote mic…"
        connection = c
        routeInput()
        guard requesting else { return }
        c.remoteObjectInterface=NSXPCInterface(with:VoiceCapture.self)
        c.exportedInterface=NSXPCInterface(with:VoiceReceiver.self)
        c.exportedObject=Delivery { [weak self] data in
            guard let self, self.generation==token else {return}
            guard let data else {self.fail("No complete remote audio. Check the Bluetooth profile.");return}
            if data.isEmpty {self.finish()} else {self.write(data)}
        }
        let lost: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in
                if let self, self.generation==token, self.connection != nil {self.fail("Remote helper unavailable.")}
            }
        }
        c.interruptionHandler=lost
        c.invalidationHandler=lost
        c.resume()
        guard let proxy=c.remoteObjectProxyWithErrorHandler({ @Sendable _ in lost() }) as? VoiceCapture else {cancel();return}
        proxy.start { @Sendable [weak self] ready in
            Task { @MainActor in
                guard let self,self.generation==token,self.requesting else {return}
                self.awaitingStart = false
                guard ready else { self.fail("Couldn’t request remote audio."); return }
                self.startShortcutIfReady()
                let sent = request()
                self.lastFrame = .now
                micLog.notice("initial HID request accepted=\(sent, privacy: .public)")
                // A missed control write or an interrupted stream gets one
                // retry within the existing hold, without pressing the shortcut again.
                self.retryRequest = Task { [weak self] in
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(325))
                        guard !Task.isCancelled, let self, self.generation == token,
                              self.requesting else { return }
                        if self.lastFrame.duration(to: .now) >= .milliseconds(650) {
                            let accepted = request()
                            micLog.notice("HID retry accepted=\(accepted, privacy: .public) frames=\(self.frames, privacy: .public)")
                            return
                        }
                    }
                }
            }
        }
        // Detect a stalled helper without imposing a total recording limit.
        watchdog = Task { [weak self] in
            var previous = -1
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled, let self, self.generation == token else { return }
                if previous == self.frames { self.fail("Remote helper stopped responding."); return }
                previous = self.frames
            }
        }
    }
    private func prepare() {
        guard published, process == nil else { return }
        guard let url = Bundle.main.url(forAuxiliaryExecutable: "RotaryVoice") else {
            message = "Audio worker missing."
            return
        }
        let worker = Process(), input = Pipe(), output = Pipe()
        worker.executableURL = url
        worker.standardInput = input
        worker.standardOutput = output
        worker.standardError = FileHandle.nullDevice
        let fd = input.fileHandleForWriting.fileDescriptor
        guard fcntl(fd, F_SETNOSIGPIPE, 1) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
            message = "Audio pipe unavailable."
            return
        }
        output.fileHandleForReading.readabilityHandler = { @Sendable [weak self] handle in
            let bytes = handle.availableData
            if bytes.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async {
                guard let self, self.process === worker, self.pipe != nil else { return }
                for byte in bytes {
                    guard let status = VoiceStatus(rawValue: byte) else { continue }
                    self.receive(status)
                }
            }
        }
        worker.terminationHandler = { @Sendable [weak self] child in
            DispatchQueue.main.async {
                guard let self, self.process === child else { return }
                self.replies?.fileHandleForReading.readabilityHandler = nil
                self.replies = nil
                self.pipe = nil
                self.process = nil
                self.inputReady = false
                if self.streaming || self.finishing { micLog.notice("worker exited during hold") }
                self.streaming = false
                self.finishing = false
                self.cancel()
                guard self.published else { return }
                self.message = "Microphone unavailable. Check setup."
                if self.retries < 3 {
                    self.retries += 1
                    self.retry = Task { [weak self] in
                        try? await Task.sleep(for: .milliseconds(500))
                        if !Task.isCancelled { self?.prepare() }
                    }
                }
            }
        }
        do { try worker.run() } catch {
            output.fileHandleForReading.readabilityHandler = nil
            message = "Couldn’t start the audio worker."
            return
        }
        process = worker
        pipe = input
        replies = output
    }

    func receive(_ status: VoiceStatus) {
        if status == .ready || status == .driverReady {
            hasSystemInput = status == .driverReady
            retries = 0
            inputReady = true
            message = ""
            return
        }
        finishing = false
        switch status {
        case .ready, .driverReady, .cancelled, .finished: break
        case .tooShort: message = "Hold the mic button a little longer."
        case .deviceLost, .inputFailed: message = "Remote input unavailable. Check setup and reselect the mic in your app."
        case .decodeFailed: message = "Couldn’t decode the remote audio."
        }
    }

    private func send(_ bytes: Data) -> Bool {
        guard let handle = pipe?.fileHandleForWriting else { return false }
        do { try handle.write(contentsOf: bytes); return true }
        catch {
            try? handle.close()
            pipe = nil
            inputReady = false
            return false
        }
    }

    private func write(_ data: Data) {
        guard requesting, streaming, data.count == 82, data.first == VoiceCommand.frame.rawValue else { return }
        if !send(data) { fail("Audio worker stopped."); return }
        lastFrame = .now
        frames += 1
        if frames == 1 { micLog.notice("first frame forwarded") }
        if message != "Remote mic active" { message = "Remote mic active" }
    }
    package func release() {
        guard requesting else {return}
        micLog.notice("release requested frames=\(self.frames, privacy: .public)")
        endShortcut()
        restoreInput()
        if awaitingStart {
            // Invalidation ends this session even if start has not replied.
            cancel()
            message = "Hold the mic button a little longer."
            return
        }
        requesting=false
        (connection?.remoteObjectProxy as? VoiceCapture)?.stop()
    }
    private func finish() {
        endShortcut()
        restoreInput()
        guard streaming else { fail("No audio from the remote."); return }
        let lostStream = requesting
        micLog.notice("helper finished beforeRelease=\(lostStream, privacy: .public) frames=\(self.frames, privacy: .public)")
        requesting = false
        retryRequest?.cancel()
        retryRequest = nil
        watchdog?.cancel()
        connection?.invalidate()
        connection = nil
        streaming = false
        finishing = send(Data([VoiceCommand.finish.rawValue]))
        message = lostStream ? "The remote stopped sending audio." : ""
    }

    private func fail(_ reason: StaticString) {
        micLog.notice("failure=\(reason.description, privacy: .public) beforeRelease=\(self.requesting, privacy: .public) frames=\(self.frames, privacy: .public)")
        cancel()
        message = reason.description
    }

    package func cancel() {
        endShortcut()
        restoreInput()
        generation &+= 1
        awaitingStart = false
        requesting = false
        retryRequest?.cancel()
        retryRequest = nil
        watchdog?.cancel()
        connection?.invalidate()
        connection = nil
        if streaming {
            micLog.notice("hold cancelled frames=\(self.frames, privacy: .public)")
            streaming = false
            finishing = send(Data([VoiceCommand.cancel.rawValue]))
        }
        message = ""
    }
}
