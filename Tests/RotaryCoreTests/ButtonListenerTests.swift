import Foundation
import Testing

@testable import RotaryCore

@MainActor
@Suite("Hearing the POP Phone's button")
struct ButtonListenerTests {
    /// Runs what Karabiner would run.
    private func run(_ command: String) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", command]
        try process.run()
        process.waitUntilExit()
    }

    @Test("The command in the rule reaches Rotary, along with the one beside it")
    func hears() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "button-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let config = folder.appending(path: "karabiner.json")
        try Data(#"{"profiles":[{"name":"P","selected":true}]}"#.utf8).write(to: config)
        let rule = KarabinerButtonRule(configURL: config, prefix: "Test \(UUID().uuidString):")
        let mark = folder.appending(path: "ran")
        try rule.write(events: [.shell("/usr/bin/touch '\(mark.path)'"), .wait(milliseconds: 1)], description: "x")
        let events = try #require(try rule.currentEvents())
        #expect(events.count == 2, "it takes no event of its own")
        let command = try #require(events[0]["shell_command"] as? String)

        var presses = 0
        let listener = ButtonListener(rule)
        var letGoes = 0
        listener.start(onPress: { presses += 1 }, onLetGo: { letGoes += 1 })
        try run(command)
        for _ in 0..<2000 where presses == 0 { try await Task.sleep(for: .milliseconds(1)) }
        #expect(presses == 1 && letGoes == 0)
        try run("/usr/bin/notifyutil -p \(rule.letGoNotification)")
        for _ in 0..<2000 where letGoes == 0 { try await Task.sleep(for: .milliseconds(1)) }
        #expect(presses == 1 && letGoes == 1)
        #expect(FileManager.default.fileExists(atPath: mark.path))

        listener.stop()
        try run(command)
        try await Task.sleep(for: .milliseconds(100))
        #expect(presses == 1, "it no longer listens")
    }
}
