import RotaryCore

/// The POP Phone, plugged in when a real one is or when it is being pretended.
/// It only looks at the list of USB devices, as Rotary does.
final class PreviewPhone: PopPhoneMonitoring, @unchecked Sendable {
    private let real: any PopPhoneMonitoring
    // Touched only on the main thread, which is where the real one reports.
    private var isReal = false
    private var onChange: (@Sendable (PopPhoneState) -> Void)?

    var isPretending = false {
        didSet { tell() }
    }

    init(real: any PopPhoneMonitoring = IOKitPopPhoneMonitor()) {
        self.real = real
    }

    func start(onChange: @escaping @Sendable (PopPhoneState) -> Void) {
        self.onChange = onChange
        real.start { [weak self] state in
            self?.isReal = state.isConnected
            self?.tell()
        }
    }

    func stop() {
        real.stop()
        onChange = nil
    }

    func refresh() {
        real.refresh()
    }

    private func tell() {
        onChange?(PopPhoneState(connection: isReal || isPretending ? .connected : .disconnected))
    }
}
