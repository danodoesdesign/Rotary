import CoreGraphics
import Foundation
import OSLog
import Testing

@testable import RotaryCore

@Suite("Pressing keys")
struct KeyTests {
    private let chord = KeyChord(flags: [.maskAlternate, .maskControl], key: 17)

    @Test("Modifiers go down first and come up last")
    func order() {
        #expect(chord.presses.map(\.code) == [59, 58, 17])
        #expect(chord.releases.map(\.code) == [17, 58, 59])
        #expect(chord.presses.last?.flags == [.maskControl, .maskAlternate])
        #expect(chord.releases.last?.flags == [])
    }

    @Test("The helper reads what the app writes")
    func line() {
        #expect(KeyChord(line: chord.line) == chord)
        let alone = KeyChord(flags: .maskSecondaryFn, key: nil)
        #expect(KeyChord(line: alone.line) == alone)
        #expect(KeyChord(line: " -") == nil)
        #expect(KeyChord(line: "nonsense") == nil)
    }

    @Test("Asking for access always opens its page, however often macOS was asked")
    @MainActor
    func settings() {
        var asked = 0
        var opened: [String] = []
        let keys = KeyPresser(ask: { asked += 1 }, open: { opened.append($0.absoluteString) })
        keys.askForPermission()
        keys.askForPermission()
        let page = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        #expect(asked == 2 && opened == [page, page])
    }

    // MARK: The helper

    /// Runs the helper's loop on a pipe, and collects the keys it lets go of.
    private func helper(_ talk: @escaping @Sendable (FileHandle) -> Void) async -> [KeyChord] {
        let pipe = Pipe()
        return await withCheckedContinuation { done in
            Thread.detachNewThread {
                var letGo: [KeyChord] = []
                KeyGuard.listen(on: pipe.fileHandleForReading.fileDescriptor, patience: 0.3) { letGo.append($0) }
                done.resume(returning: letGo)
            }
            Thread.detachNewThread {
                talk(pipe.fileHandleForWriting)
                try? pipe.fileHandleForWriting.close()
            }
        }
    }

    @Test("It lets go if the app is gone")
    func gone() async {
        let line = chord.line
        #expect(await helper { $0.write(Data("down \(line)\n".utf8)) } == [chord])
    }

    @Test("It lets go once if the app hangs")
    func hangs() async {
        let line = chord.line
        let letGo = await helper {
            $0.write(Data("down \(line)\nheld\n".utf8))
            Thread.sleep(forTimeInterval: 1)
        }
        #expect(letGo == [chord])
    }

    @Test("It stays out of the way while the app is well")
    func well() async {
        let line = chord.line
        let letGo = await helper {
            $0.write(Data("down \(line)\n".utf8))
            for _ in 0..<8 {
                Thread.sleep(forTimeInterval: 0.1)
                $0.write(Data("held\n".utf8))
            }
            $0.write(Data("up\n".utf8))
            Thread.sleep(forTimeInterval: 0.5)
        }
        #expect(letGo.isEmpty)
    }

    // MARK: What a squeeze does

    @MainActor
    private final class Keys: KeyPressing {
        var isAllowed = true
        var log: [String] = []
        func askForPermission() {}
        func press(_ chord: KeyChord) { log.append("press") }
        func release() { log.append("release") }
        func tap(_ chord: KeyChord) { log.append("tap \(chord.key ?? 0)") }
    }

    private var other: KeyChord { KeyChord(flags: .maskCommand, key: 36) }

    /// Squeezes, waits for what that presses, and lets go in one way or another.
    @MainActor
    private func log(_ action: HoldToTalk.Action, end: (HoldToTalk) -> Void) async -> [String] {
        let keys = Keys()
        let hold = HoldToTalk(keys: keys, mic: nil, pause: .milliseconds(1))
        hold.squeeze(action)
        if case .press(start: nil, _) = action {} else {
            for _ in 0..<2000 where keys.log.isEmpty { try? await Task.sleep(for: .milliseconds(1)) }
        }
        end(hold)
        // Nothing is left to do again.
        hold.letGo()
        return keys.log
    }

    @MainActor
    @Test("A shortcut at the start, at the end, or both")
    func startAndEnd() async {
        let letGo = { (hold: HoldToTalk) in hold.letGo() }
        #expect(await log(.press(start: chord, end: chord), end: letGo) == ["tap 17", "tap 17"])
        #expect(await log(.press(start: chord, end: other), end: letGo) == ["tap 17", "tap 36"])
        #expect(await log(.press(start: chord, end: nil), end: letGo) == ["tap 17"])
        #expect(await log(.press(start: nil, end: other), end: letGo) == ["tap 36"])
        #expect(await log(.hold(chord), end: letGo) == ["press", "release"])
    }

    @MainActor
    @Test("Quitting stops what was started, and does nothing else")
    func cancelled() async {
        let quit = { (hold: HoldToTalk) in hold.cancel() }
        #expect(await log(.press(start: chord, end: other), end: quit) == ["tap 17", "tap 36"])
        #expect(await log(.press(start: nil, end: other), end: quit) == [])
        #expect(await log(.hold(chord), end: quit) == ["press", "release"])
    }

    @MainActor
    @Test("One that has stopped by itself isn't started again")
    func stoppedAlready() async throws {
        let (keys, audio) = (Keys(), FakeSystemAudio())
        let mic = MicSwap(audio: audio, deviceName: { "Ting" }, armsItself: false, stillness: .zero)
        mic.setEnabled(true)
        let hold = HoldToTalk(keys: keys, mic: mic, pause: .zero)
        hold.squeeze(.press(start: chord, end: chord))
        for _ in 0..<1000 where keys.log.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
        audio.capturing = ["org.example.voice"]
        mic.evaluate()
        audio.capturing = []
        hold.letGo()
        #expect(keys.log == ["tap 17"])
        #expect(audio.defaultName == "MacBook Pro Microphone")
    }

    @MainActor
    @Test("Hex receives one start and only the matching stop, never a toggle", arguments: [true, false])
    func hexCommands(didStart: Bool) {
        let commands = OSAllocatedUnfairLock(initialState: [HexDictation.Command]())
        let hex = HexDictation(matches: { true }) { command in
            commands.withLock { $0.append(command) }
            return command == .start && didStart
        }
        let keys = Keys()
        let hold = HoldToTalk(keys: keys, mic: nil, pause: .zero)
        hold.hex = hex
        let fn = KeyChord(flags: .maskSecondaryFn, key: nil)
        for _ in 0..<2 {
            hold.squeeze(.press(start: fn, end: fn))
            hold.letGo()
            hold.cancel()
        }
        hex.finish()
        #expect(keys.log.isEmpty)
        let expected: [HexDictation.Command] = didStart ? [.start, .stop, .start, .stop] : [.start, .start]
        #expect(commands.withLock { $0 } == expected)
    }

    @MainActor
    @Test("Only a matching, enabled Fn toggle uses the Hex commands")
    func fnOnly() {
        let json = #"{"dictation_hotkey":{"keys":[{"modifier":"fn"}]},"shortcut_mode":"toggle","double_tap_only":false}"#
        #expect(HexDictation.usesFnToggle(Data(json.utf8)))
        for (key, other) in [("fn", "ctrl"), ("toggle", "hold"), ("false", "true")] {
            #expect(!HexDictation.usesFnToggle(Data(json.replacingOccurrences(of: key, with: other).utf8)))
        }
        let fn = KeyChord(flags: .maskSecondaryFn, key: nil)
        let hex = HexDictation(matches: { true }) { _ in Issue.record("unexpected command"); return false }
        #expect(hex.begin(.press(start: fn, end: chord)) == nil)
        #expect(hex.begin(.press(start: nil, end: fn)) == nil)
        #expect(hex.begin(.press(start: chord, end: chord)) == nil)
        let unavailable = HexDictation(matches: { false }) { _ in Issue.record("unexpected command"); return false }
        #expect(unavailable.begin(.press(start: fn, end: fn)) == nil)
        #expect(unavailable.begin(.hold(fn)) == nil)
        #expect(unavailable.begin(.press(start: fn, end: nil)) == nil)
    }

    @MainActor
    @Test("Fn taps toggle once and a hold stops only its own dictation", arguments: [true, false])
    func fnPressAndHold(started: Bool) {
        let commands = OSAllocatedUnfairLock(initialState: [HexDictation.Command]())
        let hex = HexDictation(matches: { true }) { command in
            commands.withLock { $0.append(command) }
            return started
        }
        let keys = Keys()
        let remote = HoldToTalk(keys: keys, mic: nil, pause: .zero)
        let handle = HoldToTalk(keys: keys, mic: nil, pause: .zero)
        remote.hex = hex
        handle.hex = hex
        let fn = KeyChord(flags: .maskSecondaryFn, key: nil)
        let tap = HoldToTalk.Action.press(start: fn, end: nil)
        remote.squeeze(tap)
        remote.letGo()
        remote.squeeze(.hold(fn))
        handle.squeeze(tap)
        handle.letGo()
        handle.squeeze(.press(start: fn, end: fn))
        handle.letGo()
        remote.cancel()
        remote.letGo()
        handle.squeeze(tap)
        handle.letGo()
        hex.finish()
        #expect(keys.log.isEmpty)
        let expected: [HexDictation.Command] = started ? [.toggle, .start, .stop, .toggle] : [.toggle, .start, .toggle]
        #expect(commands.withLock { $0 } == expected)
    }

    @MainActor
    @Test("A squeeze shorter than the hand-over presses nothing, nor does one without permission")
    func nothing() async throws {
        let keys = Keys()
        let hold = HoldToTalk(keys: keys, mic: nil, pause: .milliseconds(50))
        hold.squeeze(.hold(chord))
        hold.letGo()
        keys.isAllowed = false
        hold.squeeze(.hold(chord))
        try await Task.sleep(for: .milliseconds(200))
        #expect(keys.log.isEmpty)
    }
}
