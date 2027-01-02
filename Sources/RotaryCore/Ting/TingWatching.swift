/// Keeps an eye out for the Ting. `TingWatcher` is the real one.
@MainActor
public protocol TingWatching: AnyObject {
    var state: TingState { get }
    /// Whether an adapter is plugged in, listened to or not. It takes no
    /// microphone to know.
    var isPluggedIn: Bool { get }
    /// Whether to listen to the adapter while it is there. Without that,
    /// `state` stays at `.noAdapter`.
    var isListening: Bool { get set }
    /// Whether it waits to hear the handle being let go, or takes any pause for
    /// that.
    var listensForClick: Bool { get set }
    /// Whether its handle is squeezed, as far as its sound tells.
    var isSqueezed: Bool { get }
    /// The adapter's name as a sound input.
    var adapterName: String? { get }
    /// How loud it is right now, 0…1.
    var level: Float { get }
    /// Begins watching for the adapter. `onChange` is called whenever `state`,
    /// `isPluggedIn` or `isSqueezed` may have changed.
    func start(onChange: @escaping @MainActor () -> Void)
    /// Closes the microphone and forgets what was heard.
    func stop()
    func refresh()
}
