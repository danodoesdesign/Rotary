import RotaryCore
import RotaryUI
import Darwin

@main
enum Launch {
    @MainActor
    static func main() {
        // The same app again, which only lets go of keys if this one can't.
        if KeyGuard.runIfAsked() { return }
        if CommandLine.arguments == [CommandLine.arguments[0], "--remote-mic-status"] {
            exit(RemoteVoice.checkHelper())
        }
        if CommandLine.arguments == [CommandLine.arguments[0], "--register-remote-mic"] {
            exit(RemoteVoice.installForRotary())
        }
        RotaryApp.main()
    }
}
