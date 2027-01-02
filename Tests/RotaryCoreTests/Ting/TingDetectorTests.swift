import Testing

@testable import RotaryCore

@Suite("Deciding whether the Ting is there")
struct TingDetectorTests {
    private let adapter = AudioDevice(
        object: 7, uid: "usb-1", name: "USB Audio Device", model: "USB Audio Device:0D8C:0014")

    private func detector() -> TingDetector {
        var detector = TingDetector()
        detector.setAdapter(adapter)
        return detector
    }

    @Test("Nothing goes live without an adapter")
    func noAdapter() {
        var detector = TingDetector()
        detector.heardSqueeze()
        for _ in 0..<3 { detector.heardSilence(.pluggedIn) }
        #expect(detector.state == .noAdapter)
    }

    @Test("Where the levels show the Ting, it connects without a squeeze")
    func measured() {
        var detector = detector()
        #expect(detector.state == .unsure)
        detector.heardSilence(.pluggedIn)
        #expect(detector.state == .unsure, "one reading is not enough")
        detector.heardSilence(.pluggedIn)
        #expect(detector.state == .connected)
    }

    @Test("Without readings it only asks for a squeeze, however long it takes")
    func neverAGuess() {
        var detector = detector()
        for _ in 0..<5 { detector.heardSilence(.unsure) }
        detector.passed(TingDetector.quietBeforeSleep * 2, wasQuiet: true)
        #expect(detector.state == .unsure)
        detector.heardSqueeze()
        #expect(detector.state == .connected)
    }

    @Test("Two empty readings in a row unplug it, one does not")
    func unplugged() {
        var detector = detector()
        detector.heardSqueeze()
        detector.heardSilence(.empty)
        detector.heardSilence(.unsure)
        detector.heardSilence(.empty)
        #expect(detector.state == .connected)
        detector.heardSilence(.empty)
        #expect(detector.state == .adapterEmpty)
        for _ in 0..<2 { detector.heardSilence(.pluggedIn) }
        #expect(detector.state == .connected, "put back in, it connects again")
    }

    @Test("Five quiet minutes make it a ghost, until the next squeeze")
    func sleeps() {
        var detector = detector()
        detector.heardSqueeze()
        detector.passed(TingDetector.quietBeforeSleep - 1, wasQuiet: true)
        detector.passed(10, wasQuiet: false)
        detector.passed(TingDetector.quietBeforeSleep - 1, wasQuiet: true)
        #expect(detector.state == .connected, "a sound starts the wait again")
        detector.passed(1, wasQuiet: true)
        #expect(detector.state == .asleep)
        // On USB power it may well stay awake, and that must not flip it back.
        for _ in 0..<10 { detector.heardSilence(.pluggedIn) }
        #expect(detector.state == .asleep)
        detector.heardSqueeze()
        #expect(detector.state == .connected)
    }

    @Test("Plugged in again after it went to sleep, it connects by itself")
    func pluggedInAgain() {
        var detector = detector()
        detector.heardSqueeze()
        detector.passed(TingDetector.quietBeforeSleep, wasQuiet: true)
        for _ in 0..<2 { detector.heardSilence(.empty) }
        #expect(detector.state == .adapterEmpty)
        for _ in 0..<2 { detector.heardSilence(.pluggedIn) }
        #expect(detector.state == .connected)
    }

    @Test("Putting the adapter back starts again, even in the same port")
    func replugged() {
        var detector = detector()
        detector.heardSqueeze()
        var again = adapter
        again.object = 8
        detector.setAdapter(again)
        #expect(detector.state == .unsure)
    }

    @Test("An adapter that can't be heard, or may not be, says so")
    func cannotHear() {
        var detector = detector()
        detector.setAdapterOpened(false)
        #expect(detector.state == .adapterCannotHear)
        detector.setAdapterOpened(true)
        #expect(detector.state == .unsure)
        detector.setMicrophoneAllowed(false)
        #expect(detector.state == .noMicrophone)

        var deaf = adapter
        deaf.inputChannels = 0
        var other = TingDetector()
        other.setAdapter(deaf)
        #expect(other.state == .adapterCannotHear)
    }
}
