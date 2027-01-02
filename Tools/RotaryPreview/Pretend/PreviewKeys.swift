import RotaryCore

/// The Mac's real keys, except that nobody should have any pressed for them by
/// a pretend squeeze.
@MainActor
final class PreviewKeys: KeyPressing {
    private let real: any KeyPressing
    private let isPretending: () -> Bool
    /// For the squeeze test, which writes down what was pressed.
    var onKey: (@MainActor (_ what: String) -> Void)?

    init(_ real: any KeyPressing, isPretending: @escaping () -> Bool) {
        self.real = real
        self.isPretending = isPretending
    }

    var held: KeyChord? { real.held }
    var isAllowed: Bool { real.isAllowed }
    func askForPermission() { real.askForPermission() }
    func press(_ chord: KeyChord) {
        guard !isPretending() else { return }
        real.press(chord)
        onKey?("down")
    }
    /// Always: something real may still be held.
    func release() {
        real.release()
        onKey?("up")
    }
    func tap(_ chord: KeyChord) {
        guard !isPretending() else { return }
        real.tap(chord)
        onKey?("tap \(chord.modifiers) \(chord.key.map(String.init) ?? "")")
    }
    func finish() { real.finish() }
}
