import BarKitDevices

extension DeviceModel {
    /// Keep the long axis of the handset inside a portrait well. The coil
    /// still trails out of frame, as it does on the wide stage.
    public var inDevicePair: DeviceModel {
        if id == Self.popPhone.id {
            return framed(
                DeviceStance(
                    width: 220, height: 263,
                    resting: DevicePlacement(pitch: -58, yaw: 8, roll: -58, x: -3, y: 2, lift: 34),
                    hovering: DevicePlacement(pitch: -50, yaw: -8, roll: -56, x: -3, y: 4, lift: 62)))
        }
        if id == Self.ting.id || id == Self.fxMic.id {
            var narrow = stance
            narrow.width = 107
            narrow.height = 129
            return framed(narrow)
        }
        return self
    }
}
