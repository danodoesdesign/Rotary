import Foundation
import Testing

@testable import RotaryCore

@Suite("Mic-switch script")
struct MicSwitchScriptTests {
    @Test("The shell command survives the space in Application Support")
    func shellCommandIsQuoted() throws {
        // Karabiner runs shell_command through /bin/sh -c; an unquoted path with
        // a space splits into two words and fails with 127 (the bug shipped on
        // 2026-09-07). Prove the quoting by running a stand-in at a spaced path.
        let dir = FileManager.default.temporaryDirectory.appending(path: "Rotary Test \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = dir.appending(path: "it's here.sh")
        try "#!/bin/sh\nexit 42\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let quoted = "'" + script.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        #expect(MicSwitchScript().shellCommand.hasPrefix("'"), "the installed path is quoted the same way")
        #expect(MicSwitchScript().shellCommand.contains("Application Support/RotaryReview/switch-mic-to-handset.sh'"))

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", quoted]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 42, "the quoted command reaches the script")
        #expect(MicSwitchScript.canRun(command: quoted))
        #expect(!MicSwitchScript.canRun(command: script.path), "the unquoted path is exactly the shipped bug")
    }

    @Test("The script content names the handset and tries both Homebrew prefixes")
    func contents() {
        let text = MicSwitchScript.contents()
        #expect(text.hasPrefix("#!/bin/bash"))
        #expect(text.contains("Native Union POP Phone"))
        #expect(text.contains("/opt/homebrew/bin/SwitchAudioSource"))
        #expect(text.contains("/usr/local/bin/SwitchAudioSource"))
    }
}
