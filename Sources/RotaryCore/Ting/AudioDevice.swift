/// A sound device as Core Audio lists it: what can be known about it without
/// opening it, so without microphone access.
public struct AudioDevice: Codable, Equatable, Sendable {
    /// Core Audio's handle, a new one each time the device is plugged in.
    public var object: UInt32
    /// Identifies this device, but can change with the port it is in.
    public var uid: String
    public var name: String
    /// The same for every unit of a model, in any port. For USB devices it
    /// ends in the vendor and product, as in "USB Audio Device:0D8C:0014".
    public var model: String
    public var isUSB: Bool
    public var inputChannels: Int
    public var outputChannels: Int
    public var sampleRate: Double
    /// 0 to 1, or `nil` when the device has no such control.
    public var inputVolume: Float?
    /// Whether something is in its socket, for the few devices that can tell.
    public var isJackConnected: Bool?

    public init(
        object: UInt32 = 0, uid: String, name: String, model: String, isUSB: Bool = true, inputChannels: Int = 1,
        outputChannels: Int = 2, sampleRate: Double = 48000, inputVolume: Float? = nil, isJackConnected: Bool? = nil
    ) {
        self.object = object
        self.uid = uid
        self.name = name
        self.model = model
        self.isUSB = isUSB
        self.inputChannels = inputChannels
        self.outputChannels = outputChannels
        self.sampleRate = sampleRate
        self.inputVolume = inputVolume
        self.isJackConnected = isJackConnected
    }

    /// The part of a model that a person would recognise.
    public static func name(ofModel model: String) -> String {
        let parts = model.split(separator: ":")
        return parts.count >= 3 ? parts.dropLast(2).joined(separator: ":") : model
    }

    /// The USB vendor and product at the end of the model.
    public var usbIdentifier: (vendor: Int, product: Int)? {
        let parts = model.split(separator: ":")
        guard isUSB, parts.count >= 3, let vendor = Int(parts[parts.count - 2], radix: 16),
            let product = Int(parts[parts.count - 1], radix: 16)
        else { return nil }
        return (vendor, product)
    }
}
