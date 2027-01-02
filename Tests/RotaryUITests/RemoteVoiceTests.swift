import Foundation
import Testing
import os
@testable import RotaryCore
@testable import RotaryUI

// Exercise the actual Foundation callback queues with an in-process helper.
// This listener has no connection to a real remote, microphone or Hex.
private final class TestHelper: NSObject, NSXPCListenerDelegate, VoiceCapture {
    let delay: TimeInterval
    let accept: Bool

    init(delay: TimeInterval = 0, accept: Bool = true) {
        self.delay = delay
        self.accept = accept
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard accept else { return false }
        connection.exportedInterface = NSXPCInterface(with: VoiceCapture.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func start(_ reply: @escaping (Bool) -> Void) {
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        reply(true)
    }
    func stop() {}
    func check(_ reply: @escaping (Bool) -> Void) { reply(true) }
}

@MainActor
@Suite("Remote helper callbacks")
struct RemoteVoiceTests {
    @Test("Only the signed remote driver can temporarily replace the default input",
          arguments: ["release", "cancel", "disabled", "manual", "alreadyRemote", "legacy", "off", "failedStart"])
    func heldMicrophone(_ scenario: String) async throws {
        let uid = SoundSystem.remoteInputUID
        let initial = scenario == "alreadyRemote" ? uid : "external"
        let state = OSAllocatedUnfairLock(initialState: (input: initial, writes: [String]()))
        let sound = SoundSystem(.init(
            devices: {
                ["other", "external", uid].map { AudioDevice(uid: $0, name: "Same name", model: "") }
            },
            current: { side in side == .input ? state.withLock { $0.input } : "speakers" },
            select: { device, side in
                #expect(side == .input)
                state.withLock {
                    $0.input = device.uid
                    $0.writes.append(device.uid)
                }
                return true
            }, recorders: { [] }, watch: { _, _ in }))
        let voice = RemoteVoice(sound: sound)
        voice.receive(scenario == "legacy" ? .ready : .driverReady)
        voice.switchInputWhileHeld = scenario != "off"
        let helper = TestHelper(accept: scenario != "failedStart")
        let listener = NSXPCListener.anonymous()
        listener.delegate = helper
        listener.resume()
        defer { voice.cancel(); listener.invalidate(); withExtendedLifetime(helper) {} }
        let switches = !["alreadyRemote", "legacy", "off"].contains(scenario)
        var requested = false
        voice.begin(NSXPCConnection(listenerEndpoint: listener.endpoint)) {
            requested = true
            return true
        }
        for _ in 0..<200 where !requested && voice.isStreaming {
            try await Task.sleep(for: .milliseconds(5))
        }
        sound.finish()
        if scenario != "failedStart" {
            #expect(requested)
            #expect(state.withLock { $0.input } == (switches ? uid : initial))
        }
        switch scenario {
        case "manual":
            state.withLock { $0.input = "other" }
            voice.release()
        case "cancel": voice.cancel()
        case "disabled": voice.switchInputWhileHeld = false
        case "failedStart": #expect(!voice.isStreaming)
        default: voice.release()
        }
        sound.finish()
        let expected = scenario == "manual" ? [uid] : (switches ? [uid, initial] : [])
        #expect(state.withLock { $0.writes } == expected)
        #expect(state.withLock { $0.input } == (scenario == "manual" ? "other" : initial))
        voice.cancel()
        sound.finish()
        #expect(state.withLock { $0.writes } == expected)
    }


    @Test("A background reply requests the remote on the main actor")
    func ready() async throws {
        let helper = TestHelper()
        let listener = NSXPCListener.anonymous()
        listener.delegate = helper
        listener.resume()
        let voice = RemoteVoice()
        defer { voice.cancel(); listener.invalidate(); withExtendedLifetime(helper) {} }
        var calls = 0
        voice.begin(NSXPCConnection(listenerEndpoint: listener.endpoint)) {
            MainActor.assertIsolated()
            calls += 1
            return true
        }
        for _ in 0..<200 where calls == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(calls == 1)
    }

    @Test("A cold hold retries once in the same session before any frames arrive")
    func retryStartup() async throws {
        let helper = TestHelper()
        let listener = NSXPCListener.anonymous()
        listener.delegate = helper
        listener.resume()
        let voice = RemoteVoice()
        defer { voice.cancel(); listener.invalidate(); withExtendedLifetime(helper) {} }
        var calls = 0
        voice.begin(NSXPCConnection(listenerEndpoint: listener.endpoint)) {
            calls += 1
            return calls > 1
        }
        try await Task.sleep(for: .milliseconds(1450))
        #expect(calls == 2 && voice.isStreaming)
    }

    @Test("Release after a request prevents the delayed retry")
    func releaseBeforeRetry() async throws {
        let helper = TestHelper()
        let listener = NSXPCListener.anonymous()
        listener.delegate = helper
        listener.resume()
        let voice = RemoteVoice()
        defer { voice.cancel(); listener.invalidate(); withExtendedLifetime(helper) {} }
        var calls = 0
        voice.begin(NSXPCConnection(listenerEndpoint: listener.endpoint)) {
            calls += 1
            return true
        }
        for _ in 0..<100 where calls == 0 { try await Task.sleep(for: .milliseconds(10)) }
        voice.release()
        try await Task.sleep(for: .milliseconds(800))
        #expect(calls == 1 && !voice.isStreaming)
    }

    @Test("A refused connection reports an error without requesting audio")
    func refused() async throws {
        let helper = TestHelper(accept: false)
        let listener = NSXPCListener.anonymous()
        listener.delegate = helper
        listener.resume()
        let voice = RemoteVoice()
        defer { voice.cancel(); listener.invalidate(); withExtendedLifetime(helper) {} }
        voice.begin(NSXPCConnection(listenerEndpoint: listener.endpoint)) {
            Issue.record("Unexpected audio request")
            return false
        }
        for _ in 0..<200 where voice.message == "Starting remote mic…" {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(voice.message == "Remote helper unavailable.")
    }

    @Test("Release during startup discards a late reply and leaves the next hold intact")
    func quickRelease() async throws {
        let helper = TestHelper(delay: 0.25)
        let listener = NSXPCListener.anonymous()
        listener.delegate = helper
        listener.resume()
        let voice = RemoteVoice()
        defer { voice.cancel(); listener.invalidate(); withExtendedLifetime(helper) {} }
        voice.begin(NSXPCConnection(listenerEndpoint: listener.endpoint)) {
            Issue.record("Requested audio after release")
            return false
        }
        try await Task.sleep(for: .milliseconds(140))
        voice.release()
        #expect(voice.message == "Hold the mic button a little longer.")
        var calls = 0
        voice.begin(NSXPCConnection(listenerEndpoint: listener.endpoint)) {
            calls += 1
            return true
        }
        for _ in 0..<200 where calls == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(calls == 1)
    }

    @Test("A delayed or failed system mic switch cannot start a shortcut on the previous input",
          arguments: ["success", "refused", "quickRelease", "alreadyRemote", "helperFailed"])
    func shortcutRouting(_ scenario: String) async throws {
        let uid = SoundSystem.remoteInputUID
        let initial = scenario == "alreadyRemote" ? uid : "builtIn"
        let current = OSAllocatedUnfairLock(initialState: initial)
        let sound = SoundSystem(.init(
            devices: { ["builtIn", uid].map { AudioDevice(uid: $0, name: $0, model: "") } },
            current: { _ in current.withLock { $0 } },
            select: { device, _ in
                if device.uid == uid { Thread.sleep(forTimeInterval: 0.1) }
                guard scenario != "refused" else { return false }
                current.withLock { $0 = device.uid }
                return true
            }, recorders: { [] }, watch: { _, _ in }))
        let voice = RemoteVoice(sound: sound)
        voice.receive(.driverReady)
        voice.switchInputWhileHeld = true
        let helper = TestHelper(accept: scenario != "helperFailed")
        let listener = NSXPCListener.anonymous()
        listener.delegate = helper
        listener.resume()
        defer { voice.cancel(); listener.invalidate(); withExtendedLifetime(helper) {} }
        var starts = 0
        var ends = 0
        voice.begin(NSXPCConnection(listenerEndpoint: listener.endpoint), shortcut: { down in
            if down {
                #expect(current.withLock { $0 } == uid)
                starts += 1
            } else { ends += 1 }
        }) { true }
        if scenario == "quickRelease" { voice.release() }
        for _ in 0..<200 where starts == 0 && voice.isStreaming {
            try await Task.sleep(for: .milliseconds(5))
        }
        voice.release()
        sound.finish()
        await Task.yield()
        #expect(starts == (["success", "alreadyRemote"].contains(scenario) ? 1 : 0))
        #expect(ends == 1)
        #expect(current.withLock { $0 } == initial)
    }
}
