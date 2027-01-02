/// Something that listens to one adapter. `AdapterEar` is the real one; tests
/// and the preview app have one that makes its sound up.
public protocol SoundListening: AnyObject, Sendable {
    /// Whether the microphone may be used, asking the first time.
    func requestAccess() async -> Bool
    /// Opens that one device, and nothing else.
    /// - Returns: `false` when it could not be opened.
    func start(_ device: AudioDevice) async -> Bool
    /// Closes the device, once `start` has returned.
    func stop()
    /// What it has heard since it started or was last told to forget.
    var heard: HeardSound { get }
    func forget()
    /// Returns after this long, or sooner if the handle may have moved.
    func wait(atMost time: Duration) async
}

extension SoundListening {
    public func wait(atMost time: Duration) async { try? await Task.sleep(for: time) }
}
