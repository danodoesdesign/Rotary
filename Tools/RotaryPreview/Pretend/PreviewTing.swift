import Foundation
import RotaryCore

/// Rotary's own Ting detection, pointed at a pretend Ting or at the real
/// sound devices.
final class PreviewTing: TingWatching {
    let pretend = PretendTing()
    private let watcher: TingWatcher
    /// Told what was heard before Rotary is, for the squeeze test.
    var onHeard: (@MainActor (_ state: TingState, _ isPluggedIn: Bool, _ isSqueezed: Bool) -> Void)?

    /// - Parameter speed: How many times faster than life the pretend Ting is.
    init(
        devices: @escaping () -> [AudioDevice] = AudioDeviceList.devices, ear: any SoundListening = AdapterEar(),
        speed: Double = 1
    ) {
        let pretend = pretend
        watcher = TingWatcher(
            devices: { pretend.isAdapterIn ? [PretendTing.adapter] : devices() },
            ear: PreviewEar(pretend, real: ear, speed: speed))
    }

    /// Whether the pretend adapter is plugged in, in place of any real one.
    var isPretending: Bool {
        get { pretend.isAdapterIn }
        set {
            pretend.isAdapterIn = newValue
            watcher.refresh()
        }
    }

    // MARK: TingWatching

    var state: TingState { watcher.state }
    var isPluggedIn: Bool { watcher.isPluggedIn }
    var isListening: Bool {
        get { watcher.isListening }
        set { watcher.isListening = newValue }
    }
    var listensForClick: Bool {
        get { watcher.listensForClick }
        set { watcher.listensForClick = newValue }
    }
    var level: Float { watcher.level }
    var isSqueezed: Bool { watcher.isSqueezed }
    /// A pretend adapter can't be the Mac's microphone.
    var adapterName: String? { isPretending ? nil : watcher.adapterName }

    func start(onChange: @escaping @MainActor () -> Void) {
        watcher.start { [weak self] in
            if let self { onHeard?(state, isPluggedIn, isSqueezed) }
            onChange()
        }
    }
    func stop() { watcher.stop() }
    func refresh() { watcher.refresh() }
}
