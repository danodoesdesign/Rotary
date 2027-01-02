import Foundation
import Testing
import os

@testable import RotaryCore

/// A Mac that takes its time.
private final class SlowMac: Sendable {
    struct State {
        var devices = [AudioDevice(uid: "mac", name: "Mac", model: ""), AudioDevice(uid: "phone", name: "Phone", model: "")]
        var input = "mac"
        var log: [String] = []
        var refuses = false
        var changed: (@Sendable () -> Void)?
    }
    let state = OSAllocatedUnfairLock(uncheckedState: State())
    let delay: TimeInterval

    init(delay: TimeInterval = 0.15) { self.delay = delay }

    var source: SoundSystem.Source {
        SoundSystem.Source(
            devices: { self.answer("devices") { $0.devices } },
            current: { _ in self.state.withLock { $0.input } },
            select: { device, _ in
                self.answer("select") { state in
                    if !state.refuses { state.input = device.uid }
                    return !state.refuses
                }
            },
            recorders: { self.answer("recorders") { _ in ["app"] } },
            watch: { queue, changed in self.state.withLock { $0.changed = { queue.async(execute: changed) } } })
    }

    private func answer<Value: Sendable>(_ name: String, _ value: @escaping @Sendable (inout State) -> Value) -> Value {
        #expect(!Thread.isMainThread || name == "devices", "\(name) held up the main thread")
        Thread.sleep(forTimeInterval: delay)
        return state.withLock {
            $0.log.append(name)
            return value(&$0)
        }
    }
}

@MainActor
@Suite("The Mac's sound, without waiting for it")
struct SoundSystemTests {
    @Test("A fast release waits for the input change to land, even across repeated holds")
    func quickRemoteHolds() {
        let uid = SoundSystem.remoteInputUID
        let mac = SlowMac(delay: 0)
        mac.state.withLock { $0.devices.append(AudioDevice(uid: uid, name: "Rotary", model: "")) }
        var source = mac.source
        source.select = { device, side in
            #expect(side == .input)
            mac.state.withLock { $0.log.append("switch-" + device.uid) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.015) {
                mac.state.withLock { $0.input = device.uid }
            }
            return true
        }
        let system = SoundSystem(source)
        for _ in 0..<2 {
            system.remoteInputHeld(true) { Issue.record("Switch failed") }
            system.remoteInputHeld(false) { Issue.record("Restore failed") }
        }
        system.finish()
        #expect(mac.state.withLock { $0.input } == "mac")
        #expect(mac.state.withLock { $0.log.filter { $0.hasPrefix("switch-") } } ==
                ["switch-" + uid, "switch-mac", "switch-" + uid, "switch-mac"])
    }


    private func wait(for condition: () -> Bool) async {
        for _ in 0..<600 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    private func time(_ work: () -> Void) -> Duration { ContinuousClock().measure(work) }

    @Test("Once it knows the devices, nothing keeps the main thread waiting")
    func neverWaits() async {
        let mac = SlowMac()
        let system = SoundSystem(mac.source, settling: 0.05)
        #expect(system.devices.count == 2)
        var hasAnswer = false
        let taken = time {
            _ = system.devices
            system.reload()
            system.askWhoRecords { hasAnswer = true }
            #expect(system.select("phone", for: .input))
            #expect(system.current(.input) == "phone")
            #expect(!system.select("gone", for: .input))
        }
        #expect(taken < .milliseconds(100))
        await wait { hasAnswer }
        #expect(system.recorders == ["app"])
        system.finish()
        #expect(mac.state.withLock { $0.input } == "phone")
        #expect(mac.state.withLock { $0.log.prefix(4) } == ["devices", "devices", "recorders", "select"], "who records is asked first")
    }

    @Test("It hears of a new device, and a flood of changes is read only once or twice")
    func changes() async {
        let mac = SlowMac(delay: 0.03)
        let system = SoundSystem(mac.source)
        var calls = 0
        var observation: SoundSystem.Observation? = system.observe { calls += 1 }
        #expect(system.devices.count == 2)
        await wait { mac.state.withLock { $0.changed != nil } }
        mac.state.withLock { $0.devices.append(AudioDevice(uid: "ting", name: "Ting", model: "")) }
        for _ in 0..<20 { mac.state.withLock { $0.changed }?() }
        await wait { calls > 0 && system.devices.count == 3 }
        system.finish()
        #expect(system.devices.count == 3)
        #expect(mac.state.withLock { $0.log }.count <= 4)

        withExtendedLifetime(observation) {}
        observation = nil
        try? await Task.sleep(for: .milliseconds(60))
        let before = calls
        system.reload()
        try? await Task.sleep(for: .milliseconds(120))
        #expect(calls == before)
    }

    @Test("If macOS refuses a choice, it goes back to the truth")
    func refused() async {
        let mac = SlowMac(delay: 0.01)
        mac.state.withLock { $0.refuses = true }
        let system = SoundSystem(mac.source)
        #expect(system.select("phone", for: .input))
        #expect(system.current(.input) == "phone")
        await wait { system.current(.input) == "mac" }
        #expect(system.current(.input) == "mac")
    }

    @Test("Something else picked right after stands, once macOS has settled")
    func otherChoice() async {
        let mac = SlowMac(delay: 0.01)
        let system = SoundSystem(mac.source, settling: 0.05)
        #expect(system.select("phone", for: .input))
        system.finish()
        mac.state.withLock { $0.input = "mac" }
        await wait { system.current(.input) == "mac" }
        #expect(system.current(.input) == "mac")
    }
}
