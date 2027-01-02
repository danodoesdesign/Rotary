import Foundation
import RotaryCore
import Testing

@testable import RotaryPreview
@testable import RotaryUI

/// A POP Phone that is plugged in when a test says so.
private final class FakePhone: PopPhoneMonitoring, @unchecked Sendable {
    private var onChange: (@Sendable (PopPhoneState) -> Void)?

    func start(onChange: @escaping @Sendable (PopPhoneState) -> Void) { self.onChange = onChange }
    func stop() { onChange = nil }
    func plug(_ isIn: Bool) { onChange?(PopPhoneState(connection: isIn ? .connected : .disconnected)) }
}

/// A real microphone, which nothing here should ever open.
private final class ForbiddenEar: SoundListening, @unchecked Sendable {
    private let lock = NSLock()
    private var openings = 0

    var timesOpened: Int { lock.withLock { openings } }
    var heard: HeardSound { HeardSound() }
    func requestAccess() async -> Bool { true }
    func start(_ device: AudioDevice) async -> Bool {
        lock.withLock { openings += 1 }
        return false
    }
    func stop() {}
    func forget() {}
}

/// Real keys, which nothing here should ever press.
@MainActor
private final class ForbiddenKeys: KeyPressing {
    private(set) var log: [String] = []
    let isAllowed = true
    func askForPermission() { log.append("ask") }
    func press(_ chord: KeyChord) { log.append("press") }
    func release() { log.append("release") }
    func tap(_ chord: KeyChord) { log.append("tap") }
}

@MainActor
@Suite("The preview's pretend devices", .timeLimit(.minutes(1)))
struct PreviewSessionTests {
    private let real = FakePhone()
    private let ear = ForbiddenEar()
    private let keys = ForbiddenKeys()

    private func makeSession(test: TingTest? = nil) throws -> PreviewSession {
        let suite = "RotaryPreviewTests"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return PreviewSession(
            defaults: defaults, phone: PreviewPhone(real: real),
            ting: PreviewTing(devices: { [] }, ear: ear, speed: 3), test: test ?? TingTest(devices: { [] }),
            keys: keys)
    }

    private func wait(for condition: () -> Bool) async -> Bool {
        for _ in 0..<4000 where !condition() && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2)) }
        return condition()
    }

    @Test("The phone is connected when it is really in or pretended to be")
    func phone() async throws {
        let session = try makeSession()
        await session.model.start()
        #expect(!session.model.isConnected)
        session.isPhonePluggedIn = true
        #expect(await wait { session.model.isConnected })
        session.pressButton()
        #expect(session.model.press.count == 1, "a pretend press is shown")
        #expect(keys.log.isEmpty)
        real.plug(true)
        session.isPhonePluggedIn = false
        try await Task.sleep(for: .milliseconds(30))
        #expect(session.model.isConnected, "a real one is still in")
        real.plug(false)
        #expect(await wait { !session.model.isConnected })
        session.stop()
    }

    @Test("The pretend Ting goes through the real detection")
    func ting() async throws {
        let session = try makeSession()
        session.model.setDevice(.ting)
        await session.model.start()
        #expect(session.model.tingState == .noAdapter)
        session.isAdapterPluggedIn = true
        #expect(await wait { session.model.tingState == .unsure })
        try await Task.sleep(for: .milliseconds(100))
        #expect(session.model.tingState == .unsure, "silence is no proof")
        session.sayHello()
        #expect(await wait { session.model.tingState.isConnected })
        session.model.setShortcut(KeyboardShortcutSpec(keyCode: 97, modifiers: [.control]), for: .tingHold)
        let before = session.model.press.count
        session.sayHello()
        #expect(await wait { session.model.press.count > before }, "the light comes on")
        #expect(keys.log.isEmpty, "pretending presses no keys")
        session.isAdapterPluggedIn = false
        #expect(await wait { session.model.tingState == .noAdapter })
        #expect(ear.timesOpened == 0, "pretending opens no microphone")
        session.stop()
    }

    @Test("It keeps to its own name, settings and files")
    func identity() throws {
        #expect(PreviewIdentity.bundleIdentifier == "org.example.review.RotaryPreview")
        #expect(PreviewIdentity.support.lastPathComponent == "Rotary Preview")
        #expect(!PreviewIdentity.rulePrefix.hasPrefix(KarabinerButtonRule.descriptionPrefix))
        #expect(TingTest.library.path.hasPrefix(PreviewIdentity.support.path))
        let item = PretendLoginItem()
        try item.setEnabled(true)
        #expect(item.isEnabled)
    }

    @Test("The guided test takes over from pretending")
    func guidedTest() async throws {
        let bench = Bench(steps: TingTestStep.all.filter { !$0.id.hasPrefix("effect-") && $0.id != "held" })
        let session = try makeSession(test: bench.test)
        session.model.setDevice(.ting)
        await session.model.start()
        session.isAdapterPluggedIn = true
        session.openTest()
        #expect(session.page == .test)
        #expect(session.model.tingState == .noAdapter, "Rotary itself stands aside")
        #expect(!session.isAdapterPluggedIn)
        await bench.follow()
        #expect(bench.test.result?.tellsEmptyApart == true)
        session.closeTest()
        #expect(session.page == .menu)
        session.stop()
    }
}
