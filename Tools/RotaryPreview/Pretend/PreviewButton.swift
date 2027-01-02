import RotaryCore

/// The POP Phone's button, really pressed or only pretended. A pretend press
/// goes no further than Rotary: Karabiner, which presses the keys, never sees it.
@MainActor
final class PreviewButton: ButtonListening {
    private let real: (any ButtonListening)?
    private var onPress: (@MainActor () -> Void)?

    init(real: (any ButtonListening)? = nil) {
        self.real = real
    }

    func start(onPress: @escaping @MainActor () -> Void, onLetGo: @escaping @MainActor () -> Void) {
        self.onPress = onPress
        real?.start(onPress: onPress, onLetGo: onLetGo)
    }

    func stop() {
        real?.stop()
        onPress = nil
    }

    func pretendToPress() { onPress?() }
}

/// How long that button is held, heard from a real phone or only pretended.
@MainActor
final class PreviewHold: ButtonHolding {
    /// How long the next press is pretended to last, if it is a pretend one.
    var pretendLength: Duration?
    /// Whether what is held now is only pretended, so that no keys are pressed.
    private(set) var isPretending = false

    private let real: any ButtonHolding
    private var onChange: (@MainActor () -> Void)?
    private var isPretendHeld = false
    private var pretending: Task<Void, Never>?

    init(real: any ButtonHolding = ButtonHoldWatcher()) {
        self.real = real
    }

    var isHeld: Bool { isPretendHeld || real.isHeld }

    func start(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        real.start(onChange: onChange)
    }

    func stop() {
        pretending?.cancel()
        (isPretendHeld, isPretending) = (false, false)
        real.stop()
        onChange = nil
    }

    func press() {
        letGo()
        guard let length = pretendLength else { return real.press() }
        pretendLength = nil
        (isPretendHeld, isPretending) = (true, true)
        onChange?()
        pretending = Task { [weak self] in
            try? await Task.sleep(for: length)
            if !Task.isCancelled { self?.letGo() }
        }
    }

    func letGoSignalled() { real.letGoSignalled() }

    private func letGo() {
        pretending?.cancel()
        guard isPretendHeld else { return }
        isPretendHeld = false
        onChange?()
        isPretending = false
    }
}
