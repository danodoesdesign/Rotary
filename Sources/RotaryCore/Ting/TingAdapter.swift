/// Which sound device the Ting is plugged into. The Ting has a plain headphone
/// plug, so the Mac only ever sees the adapter on the end of it.
public enum TingAdapter {
    /// C-Media makes the chip in most plain USB sound adapters, including the
    /// one the Ting was tried with.
    static let genericVendor = 0x0D8C
    /// Apple's USB-C to headphone socket adapter.
    static let apple = (vendor: 0x05AC, product: 0x110A)
    /// What plain adapters of other makes tend to call themselves. Webcams and
    /// headsets carry their own names, and are left alone.
    static let plainNames = ["usb audio device", "pnp sound", "pnp audio", "headphone jack", "3.5mm", "3.5 mm"]

    /// The adapter to listen to, a known one before any other plain one.
    public static func find(in devices: [AudioDevice]) -> AudioDevice? {
        // Some adapters are listed as one device for sound in and another for
        // sound out; the one with an input is the one worth having.
        let devices = devices.sorted { $0.inputChannels > $1.inputChannels }
        return devices.first(where: isKnown) ?? devices.first { $0.inputChannels > 0 && isPlain($0) }
    }

    private static func isKnown(_ device: AudioDevice) -> Bool {
        guard let usb = device.usbIdentifier else { return false }
        return usb.vendor == genericVendor || usb == apple
    }

    private static func isPlain(_ device: AudioDevice) -> Bool {
        let name = device.name.lowercased()
        return device.isUSB && device.name != PopPhoneIdentifier.audioDeviceName
            && plainNames.contains { name.contains($0) }
    }
}
