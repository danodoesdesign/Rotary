import Foundation

/// The shell script the Karabiner button rule runs before sending the app its
/// shortcut: it makes the POP Phone the default input, so the dictation that
/// starts a moment later records from the handset. Forward-only — Rotary
/// itself restores the previous mic when the handset goes idle.
///
/// Rotary writes the script into its own Application Support folder, so the
/// rule never depends on files outside the app. It needs `SwitchAudioSource`
/// from Homebrew's `switchaudio-osx` (see the README).
public struct MicSwitchScript: Sendable {
    public let installedURL: URL

    /// - Parameter folder: The app's own, in Application Support.
    public init(folder: String = "RotaryReview") {
        installedURL = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/\(folder)/switch-mic-to-handset.sh")
    }

    /// Candidate locations for `SwitchAudioSource` (Apple silicon and Intel
    /// Homebrew); the script tries them in order.
    static let switchAudioSourcePaths = [
        "/opt/homebrew/bin/SwitchAudioSource",
        "/usr/local/bin/SwitchAudioSource",
    ]

    public static func contents(deviceName: String = PopPhoneIdentifier.audioDeviceName) -> String {
        """
        #!/bin/bash
        # Installed by Rotary. Makes the POP Phone the system input device before
        # the app the handset button drives opens the mic. Rotary restores the
        # previous mic when the handset goes idle. Needs switchaudio-osx:
        #   brew install switchaudio-osx
        set -u
        for SAS in \(switchAudioSourcePaths.joined(separator: " ")); do
          if [ -x "$SAS" ]; then
            exec "$SAS" -t input -s "\(deviceName)" >/dev/null 2>&1
          fi
        done
        exit 1

        """
    }

    /// The script as a `shell_command` for Karabiner, which runs it through
    /// `/bin/sh -c`. The path lives under "Application Support", so it must be
    /// quoted or the shell splits it at the space and finds nothing.
    public var shellCommand: String {
        "'" + installedURL.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Whether `/bin/sh -c` — the way Karabiner runs `shell_command` — can
    /// reach and execute the script at `command`. Uses `test -x`, so it has no
    /// side effects; it catches a path the shell would split or a lost
    /// executable bit before the button silently does nothing.
    public func canRun() -> Bool {
        Self.canRun(command: shellCommand)
    }

    static func canRun(command: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "test -x \(command)"]
        process.standardOutput = nil
        process.standardError = nil
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// Writes the script (executable) if it is missing or out of date.
    public func install() throws {
        let url = installedURL
        let data = Data(Self.contents().utf8)
        if let existing = try? Data(contentsOf: url), existing == data {
            return
        }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }
}
