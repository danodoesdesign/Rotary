import CoreGraphics

/// Keys that go down together: modifiers first, then at most one other key.
public struct KeyChord: Hashable, Sendable {
    /// Hardware key codes of the modifiers, in the order they go down.
    public let modifiers: [UInt16]
    public let key: UInt16?

    /// - Parameter flags: The modifiers, which are sent as the left-hand keys.
    public init(flags: CGEventFlags, key: UInt16?) {
        modifiers = Self.codes.filter { flags.contains($0.flag) }.map(\.code)
        self.key = key
    }

    private static let codes: [(code: UInt16, flag: CGEventFlags)] = [
        (63, .maskSecondaryFn), (59, .maskControl), (58, .maskAlternate), (56, .maskShift), (55, .maskCommand),
    ]

    /// A tap releases all its keys, which would end a concurrent hold early.
    public func overlaps(_ other: KeyChord) -> Bool {
        let codes = Set(presses.map(\.code))
        return other.presses.contains { codes.contains($0.code) }
    }

    /// Every key event of pressing it, with the modifiers held at each.
    var presses: [(code: UInt16, flags: CGEventFlags)] {
        var flags = CGEventFlags()
        var events: [(UInt16, CGEventFlags)] = []
        for modifier in modifiers {
            flags.formUnion(Self.flag(of: modifier))
            events.append((modifier, flags))
        }
        if let key { events.append((key, flags)) }
        return events
    }

    /// The same for letting go of it, the other way round.
    var releases: [(code: UInt16, flags: CGEventFlags)] {
        var flags = modifiers.reduce(into: CGEventFlags()) { $0.formUnion(Self.flag(of: $1)) }
        var events: [(UInt16, CGEventFlags)] = []
        if let key { events.append((key, flags)) }
        for modifier in modifiers.reversed() {
            flags.subtract(Self.flag(of: modifier))
            events.append((modifier, flags))
        }
        return events
    }

    private static func flag(of code: UInt16) -> CGEventFlags {
        codes.first { $0.code == code }?.flag ?? []
    }

    // MARK: As a line of text, for the helper

    var line: String {
        "\(modifiers.map(String.init).joined(separator: "+")) \(key.map(String.init) ?? "-")"
    }

    init?(line: some StringProtocol) {
        let parts = line.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        modifiers = parts[0].split(separator: "+").compactMap { UInt16($0) }
        key = UInt16(parts[1])
        guard !modifiers.isEmpty || key != nil else { return nil }
    }
}
