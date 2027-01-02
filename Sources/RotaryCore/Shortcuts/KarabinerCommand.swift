import Foundation

/// Karabiner-Elements' own command line tool.
enum KarabinerCommand {
    /// Where newer and older versions keep it.
    private static let paths = [
        "/Applications/Karabiner-Elements.app/Contents/Helpers/karabiner_cli",
        "/Library/Application Support/org.pqrs/Karabiner-Elements/bin/karabiner_cli",
    ]

    /// Sets a variable that rules can look at. Without the tool, nothing happens.
    @Sendable
    static func setVariable(_ name: String, to value: Int) {
        guard let path = paths.first(where: FileManager.default.isExecutableFile) else { return }
        let process = Process()
        process.executableURL = URL(filePath: path)
        process.arguments = ["--set-variables", "{\"\(name)\":\(value)}"]
        process.standardOutput = nil
        process.standardError = nil
        try? process.run()
    }
}
