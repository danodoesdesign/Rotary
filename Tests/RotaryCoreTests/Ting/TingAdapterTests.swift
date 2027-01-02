import Testing

@testable import RotaryCore

@Suite("Finding the Ting's adapter")
struct TingAdapterTests {
    private let builtIn = AudioDevice(
        uid: "BuiltInMicrophoneDevice", name: "MacBook Pro Microphone", model: "Digital Mic", isUSB: false)
    private let popPhone = AudioDevice(
        uid: "pop", name: PopPhoneIdentifier.audioDeviceName, model: "Native Union POP Phone:2D1D:000F")
    private let webcam = AudioDevice(uid: "cam", name: "Webcam", model: "Webcam:046D:0892")
    private let generic = AudioDevice(uid: "usb", name: "USB Audio Device", model: "USB Audio Device:0D8C:0014")
    private let apple = AudioDevice(
        uid: "apple", name: "USB-C to 3.5mm Headphone Jack Adapter", model: "Adapter:05AC:110A", inputChannels: 0)

    @Test("It knows the plain USB adapters and Apple's")
    func known() {
        #expect(TingAdapter.find(in: [builtIn, popPhone, webcam]) == nil)
        #expect(TingAdapter.find(in: [builtIn, popPhone, webcam, generic]) == generic)
        #expect(TingAdapter.find(in: [apple, builtIn]) == apple)
    }

    @Test("An adapter listed twice is the one with an input")
    func listedTwice() {
        var output = generic
        output.uid = "usb-out"
        output.inputChannels = 0
        #expect(TingAdapter.find(in: [output, generic]) == generic)
    }

    @Test("A plain adapter of another make will do, a webcam or the POP Phone never")
    func others() {
        let other = AudioDevice(uid: "other", name: "USB PnP Sound Device", model: "USB PnP Sound Device:1234:5678")
        #expect(TingAdapter.find(in: [builtIn, popPhone, webcam, other]) == other)
        #expect(TingAdapter.find(in: [other, generic]) == generic)
    }
}
