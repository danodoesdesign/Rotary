import AppKit
import BarKit
import RotaryCore
import SwiftUI
import Testing

@testable import RotaryPreview
@testable import RotaryUI

private struct NoPhone: PopPhoneMonitoring {
    func start(onChange: @escaping @Sendable (PopPhoneState) -> Void) {}
    func stop() {}
}

/// The four Consumer Control buttons advertised by the A1513 on macOS.
@MainActor private final class PreviewRemote: RemoteWatching {
    let availableButtons: Set<RemoteButton> = [.menu, .playPause, .louder, .quieter]
    func start(_ change: @escaping @MainActor (RemoteConnection) -> Void) { change(.connected) }
    func listenExclusively(_ receive: @escaping @MainActor (RemoteButton, Bool) -> Void) -> Bool {
        Issue.record("An empty shortcut list must leave the remote alone")
        return false
    }
    func silence() {}
    func refresh() {}
    func stop() {}
}

/// Draws its buttons as a window in use does.
private final class ActiveWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

/// Lays every page out in a window nobody sees. Set ROTARY_PREVIEW_PICTURES to
/// a folder to have pictures of them saved there.
@MainActor
@Suite("The preview's pages", .timeLimit(.minutes(1)))
struct PreviewPagesTests {

    private func session(_ bench: Bench, remote: PreviewRemote? = nil) throws -> PreviewSession {
        let suite = "RotaryPreviewTests.pages"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return PreviewSession(
            remoteWatcher: remote, defaults: defaults, phone: PreviewPhone(real: NoPhone()), ting: PreviewTing(devices: { [] }, ear: PretendEar(PretendTing()), speed: 30),
            test: bench.test)
    }

    /// - Returns: The page as it is drawn, after checking that all of it fits.
    @discardableResult
    private func draw(_ session: PreviewSession, _ name: String, isDark: Bool = false) throws -> NSBitmapImageRep {
        let size = CGSize(width: session.model.wiredEnabled ? 1000 : 460, height: 720)
        session.appearance = isDark ? .dark : .light
        // An offscreen picture cannot see Metal, so the devices stand still.
        let host = NSHostingView(
            rootView: PreviewWindow(session: session)
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.stillTime, 0)
                .environment(\.controlActiveState, .key))
        let appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        let window = ActiveWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = host
        window.setFrameOrigin(CGPoint(x: -20_000, y: -20_000))
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
        #expect(host.fittingSize == size)
        let picture = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
        picture.size = size
        host.cacheDisplay(in: host.bounds, to: picture)
        window.close()
        if let folder = ProcessInfo.processInfo.environment["ROTARY_PREVIEW_PICTURES"] {
            let url = URL(filePath: folder).appending(path: "\(name)-\(isDark ? "dark" : "light").png")
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try #require(picture.representation(using: .png, properties: [:])).write(to: url)
        }
        return picture
    }

    @Test("The Dock icon is drawn")
    func icon() throws {
        let icon = try #require(PreviewIcon.image())
        #expect(icon.size == CGSize(width: 256, height: 256))
        if let folder = ProcessInfo.processInfo.environment["ROTARY_PREVIEW_PICTURES"] {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            let picture = try #require(icon.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try #require(picture.representation(using: .png, properties: [:]))
                .write(to: URL(filePath: folder).appending(path: "icon.png"))
        }
    }

    @Test("The menu can recover from no devices and open a full-width remote editor")
    func remoteOnly() async throws {
        let session = try session(Bench())
        await session.model.start()
        defer { session.stop() }
        let model = session.model
        let remote = try #require(model.remote)
        model.setWiredEnabled(false)
        #expect(model.shelf == .empty)
        try draw(session, "no-devices")
        remote.pretend(true)
        remote.openShortcuts()
        #expect(model.shelf == .secondary && model.editingRemote)
        try draw(session, "remote-only")
        try draw(session, "remote-only", isDark: true)
        remote.pretend(false)
        #expect(model.shelf == .empty)
        model.setWiredEnabled(true)
        #expect(model.shelf == .primary)
    }

    @Test("The Siri Remote editor fits with unavailable buttons and no timed controls")
    func remoteEditor() async throws {
        let session = try session(Bench(), remote: PreviewRemote())
        session.model.setRemoteEnabled(true)
        await session.model.start()
        defer { session.stop() }
        let remote = try #require(session.model.remote)
        remote.openShortcuts()
        #expect(remote.connected && remote.unavailable(.mic) && !remote.active)
        try draw(session, "remote-editor")
        try draw(session, "remote-editor", isDark: true)
    }

    @Test("The menu beside every device in both states")
    func menu() async throws {
        let session = try session(Bench())
        await session.model.start()
        try draw(session, "menu-empty")
        session.isPhonePluggedIn = true
        for _ in 0..<2000 where !session.model.isConnected { try await Task.sleep(for: .milliseconds(2)) }
        session.model.remote?.pretend(true)
        try draw(session, "menu-phone")
        #expect(session.model.remote?.connected == true)
        session.model.setDevice(.ting)
        session.model.setTingColour(.fxMic)
        session.isAdapterPluggedIn = true
        session.sayHello()
        for _ in 0..<2000 where !session.model.tingState.isConnected { try await Task.sleep(for: .milliseconds(2)) }
        try draw(session, "menu-fx-mic")
        session.model.remote?.simulate(.home)
        try draw(session, "menu-fx-mic", isDark: true)
        session.stop()
    }

    @Test("The guided test from start to finish")
    func guidedTest() async throws {
        let bench = Bench()
        let session = try session(bench)
        session.openTest()
        try draw(session, "test-1-start")
        bench.test.start()
        await bench.wait { bench.test.stage == .asking }
        bench.ting.isAdapterIn = true
        bench.test.done()
        await bench.wait { bench.test.problem != nil }
        try draw(session, "test-2-problem")
        bench.test.stop()
        await bench.follow(until: "released")
        try draw(session, "test-3-asking")
        bench.test.stop()
        await bench.follow(until: "hello")
        bench.ting.letGo()
        bench.ting.squeeze()
        await bench.wait { bench.test.squeezes == 1 }
        try draw(session, "test-4-hello")
        bench.test.stop()
        await bench.follow()
        try draw(session, "test-5-findings")
        try draw(session, "test-5-findings", isDark: true)
        bench.test.stop()
    }

    @Test("The squeeze test from start to finish")
    func squeezeTest() async throws {
        let library = URL.temporaryDirectory.appending(path: "squeezes-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: library) }
        let suite = "RotaryPreviewTests.squeezepages"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(ChosenDevice.ting.rawValue, forKey: "device")
        let tape = SqueezeTape()
        // Slow enough to draw, then in a hurry.
        let test = SqueezeTest(tape: tape, library: library, watchesSound: false, scale: 0.4)
        let session = PreviewSession(
            defaults: defaults, phone: PreviewPhone(real: NoPhone()), ting: PreviewTing(devices: { [] }, ear: PretendEar(PretendTing()), speed: 30),
            test: Bench().test, tape: tape, squeezes: test)
        await session.model.start()
        session.openSqueezes()
        try draw(session, "squeeze-1-start")
        test.start()
        try draw(session, "squeeze-2-problem")
        session.isAdapterPluggedIn = true
        test.start()
        for _ in 0..<3000 where test.stage != .moving { try await Task.sleep(for: .milliseconds(2)) }
        try draw(session, "squeeze-3-moving")
        while test.isRunning, test.stage != .music, !Task.isCancelled {
            test.skip()
            try await Task.sleep(for: .milliseconds(10))
        }
        try draw(session, "squeeze-4-music")
        test.musicIsPlaying()
        for _ in 0..<3000 where test.stage == .music { try await Task.sleep(for: .milliseconds(2)) }
        while test.isRunning, !Task.isCancelled {
            test.skip()
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(test.outcomes.count == test.steps.count)
        try draw(session, "squeeze-5-finished")
        try draw(session, "squeeze-5-finished", isDark: true)
        session.stop()
    }

    @Test("Bad news fits too")
    func badNews() async throws {
        let bench = Bench(emptyLevel: -84, steps: TingTestStep.all.filter { $0.id != "asleep" })
        let session = try session(bench)
        session.openTest()
        await bench.follow(until: "hello")
        bench.ting.letGo()
        bench.test.done()
        await bench.wait { bench.test.step.id != "hello" }
        for _ in 0..<3 {
            let position = bench.test.position
            bench.test.done()
            await bench.wait { bench.test.position != position }
        }
        while bench.test.isRunning, !Task.isCancelled {
            await bench.act(on: bench.test.step)
            let position = bench.test.position
            await bench.wait { bench.test.position != position || !bench.test.isRunning }
        }
        try draw(session, "test-6-bad-news")

        let refused = Bench(isAllowed: false)
        let other = try self.session(refused)
        other.openTest()
        await refused.follow()
        try draw(other, "test-7-microphone")
    }
}
