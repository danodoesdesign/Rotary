import Foundation
import RotaryCore

/// Listens to whichever adapter it is given, pretend or real.
final class PreviewEar: SoundListening, @unchecked Sendable {
    private let real: any SoundListening
    private let pretend: PretendEar
    private let ting: PretendTing

    init(_ ting: PretendTing, real: any SoundListening = AdapterEar(), speed: Double = 1) {
        self.ting = ting
        self.real = real
        pretend = PretendEar(ting, speed: speed)
    }

    private var current: any SoundListening { ting.isAdapterIn ? pretend : real }

    var heard: HeardSound { current.heard }

    /// Pretending needs no microphone, so it does not ask for one.
    func requestAccess() async -> Bool { await current.requestAccess() }

    func start(_ device: AudioDevice) async -> Bool {
        stop()
        return await device.uid == PretendTing.adapter.uid ? pretend.start(device) : real.start(device)
    }

    func stop() {
        real.stop()
        pretend.stop()
    }

    func wait(atMost time: Duration) async { await current.wait(atMost: time) }

    func forget() { current.forget() }
}
