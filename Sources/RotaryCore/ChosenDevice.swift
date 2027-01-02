/// The wired device Rotary uses, independent of a Bluetooth remote.
public enum ChosenDevice: String, CaseIterable, Identifiable, Sendable {
    case popPhone
    case ting

    public var id: Self { self }

    public var name: String {
        switch self {
        case .popPhone: "POP Phone"
        case .ting: "Ting"
        }
    }

    public var other: ChosenDevice {
        self == .popPhone ? .ting : .popPhone
    }
}

/// The two colours of the EP-2350, each sold under its own name. A Mac can't
/// tell them apart.
public enum TingColour: String, CaseIterable, Identifiable, Sendable {
    case ting
    case fxMic

    public var id: Self { self }

    public var name: String {
        switch self {
        case .ting: "Ting FX"
        case .fxMic: "FX-MIC"
        }
    }

    /// Its maker, number and name in full.
    public var technicalName: String {
        switch self {
        case .ting: "teenage engineering EP-2350 Ting"
        case .fxMic: "teenage engineering EP-2350 FX-MIC"
        }
    }
}
