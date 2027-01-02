/// What Rotary knows about the Ting. The Mac cannot see the Ting itself, only
/// the adapter it is plugged into, so there are more answers than yes and no.
public enum TingState: String, CaseIterable, Codable, Sendable {
    case noAdapter
    /// The adapter offers the Mac no sound to listen to.
    case adapterCannotHear
    case noSignal
    case adapterEmpty
    /// The adapter is in, and nothing yet shows that the Ting is.
    case unsure
    /// It was there, and has been quiet for so long that it has gone to sleep.
    case asleep
    case noMicrophone
    case connected

    public var isConnected: Bool { self == .connected }

    /// The line under its name in the menu.
    public var statusText: String {
        switch self {
        case .noAdapter: "Not connected"
        case .adapterCannotHear: "Your Mac can’t hear this adapter."
        case .noSignal: "No signal. Try Refresh."
        case .adapterEmpty: "Adapter found. Plug in the microphone."
        case .unsure: "Squeeze the handle to connect it."
        case .asleep: "Asleep. Squeeze the handle to wake it."
        case .noMicrophone: "Allow microphone access to find it."
        case .connected: "Connected"
        }
    }
}
