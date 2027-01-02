/// What an app is doing while its `OperationGate` is held, for the header's
/// status line and spinner. Apps declare their own enum; `StandardActivity`
/// covers the refresh every app has.
public protocol MenuActivity: Equatable, Sendable {
    /// Shown beside the connection state while the operation runs, or `nil`
    /// for operations too quick to be worth naming.
    var statusText: String? { get }
    /// Whether the header shows a spinner at all. Defaults to `true`.
    var showsIndicator: Bool { get }
}

extension MenuActivity {
    public var showsIndicator: Bool { true }
}

/// The activities every menu bar app has.
public enum StandardActivity: MenuActivity {
    case refreshing

    public var statusText: String? {
        switch self {
        case .refreshing:
            "Refreshing"
        }
    }
}
