import Foundation
import OSLog
import Observation

/// Moves the Mac's sound to a device and back again, when asked to or, if
/// that is wanted, for as long as the device is there.
///
/// What to go back to is written down, so that it is still known after a crash.
/// If the user picks something else in macOS meanwhile, that stands.
@MainActor
@Observable
public final class SoundSwitch {
    /// What is written down.
    public struct Memory: Codable, Equatable, Sendable {
        /// What the Mac used before, or last used that wasn't the device.
        var usual: [SoundSide: String] = [:]
        var taken: [SoundSide: Taken] = [:]

        public init() {}
    }

    struct Taken: Codable, Equatable, Sendable {
        /// The device's name.
        var device: String
        /// Whether it goes back by itself.
        var isAutomatic: Bool
    }

    /// The sides the Mac uses the device for now.
    public private(set) var using: Set<SoundSide> = []
    /// Those it could.
    public private(set) var available: Set<SoundSide> = []
    /// The name of what each would go back to.
    public private(set) var usualNames: [SoundSide: String] = [:]

    @ObservationIgnored private var memory: Memory {
        didSet { if memory != oldValue { save(memory) } }
    }
    @ObservationIgnored private let selection: any SoundSelecting
    @ObservationIgnored private let save: (Memory) -> Void
    @ObservationIgnored private var device: String?
    /// The device to move to whenever it is there.
    @ObservationIgnored private var automatic: String?
    /// The sides still to be moved: the sound of a device arrives after it does.
    @ObservationIgnored private var pending: Set<SoundSide> = []
    /// What was just selected, which macOS takes a moment to agree with.
    @ObservationIgnored private var expected: [SoundSide: (identifier: String, until: ContinuousClock.Instant)] = [:]
    @ObservationIgnored private let settling: Duration
    @ObservationIgnored private var checking: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private let logger = Logger(subsystem: "org.example.review.Rotary", category: "sound")

    private static let builtIn: [SoundSide: String] = [
        .input: "BuiltInMicrophoneDevice", .output: "BuiltInSpeakerDevice",
    ]

    /// - Parameter settling: How long macOS gets to finish a change before
    ///   it is read.
    public init(
        _ selection: any SoundSelecting, memory: Memory = Memory(), settling: Duration = .milliseconds(400),
        save: @escaping (Memory) -> Void = { _ in }
    ) {
        self.selection = selection
        self.memory = memory
        self.settling = settling
        self.save = save
    }

    // MARK: Running

    /// Nothing is read or moved until there is a device to `follow`.
    public func start() {
        guard !isRunning else { return }
        isRunning = true
        selection.startObserving { [weak self] in self?.checkSoon() }
    }

    /// Goes back from what it moved by itself. What the user moved stays.
    public func stop() {
        guard isRunning else { return }
        follow(device, isAutomatic: false)
        isRunning = false
        checking?.cancel()
        selection.stopObserving()
    }

    /// Follows this device.
    /// - Parameters:
    ///   - device: Its name as a sound device, or `nil` if it has none now.
    ///   - sides: What the Mac could use it for.
    ///   - isAutomatic: Whether to move those to it for as long as it is here.
    public func follow(
        _ device: String?, sides: Set<SoundSide> = Set(SoundSide.allCases), isAutomatic: Bool
    ) {
        guard isRunning else { return }
        let automatic = isAutomatic ? device : nil
        if device == self.device, automatic == self.automatic, sides == self.sides { return }
        list = selection.devices()
        for (side, taken) in memory.taken where taken.isAutomatic && taken.device != automatic { goBack(side) }
        if automatic != self.automatic { pending = automatic == nil ? [] : sides }
        (self.device, self.automatic, self.sides) = (device, automatic, sides)
        check()
    }

    @ObservationIgnored private var sides: Set<SoundSide> = []

    // MARK: Moving

    /// Moves one side to the device, or back.
    public func toggle(_ side: SoundSide) {
        check()
        if using.contains(side) {
            goBack(side)
        } else if let device {
            take(side, for: device, isAutomatic: false)
        }
        check()
    }

    /// Whether a side was moved here, and so isn't anybody else's to move back.
    public func isHolding(_ side: SoundSide) -> Bool { memory.taken[side] != nil }

    private func take(_ side: SoundSide, for name: String, isAutomatic: Bool) {
        guard let target = find(name, side) else { return }
        let now = current(side)
        if now != target.uid {
            guard select(target.uid, side) else { return }
            if let now { memory.usual[side] = now }
        }
        pending.remove(side)
        memory.taken[side] = Taken(device: name, isAutomatic: isAutomatic)
        logger.notice("\(side.rawValue, privacy: .public) to \(name, privacy: .public)")
    }

    /// Goes back from the device, whether it is still there or not. If the user
    /// had picked something else, `check` has noticed, and nothing is taken.
    private func goBack(_ side: SoundSide) {
        let wasTaken = memory.taken[side] != nil
        memory.taken[side] = nil
        pending.remove(side)
        let isLeftOver = device.flatMap { find($0, side) }?.uid == current(side)
        if wasTaken || isLeftOver { restore(side) }
    }

    private func restore(_ side: SoundSide) {
        guard let target = target(side), target.uid != current(side), select(target.uid, side) else { return }
        logger.notice("\(side.rawValue, privacy: .public) back to \(target.name, privacy: .public)")
    }

    /// What it was, or the Mac's own if that is gone.
    private func target(_ side: SoundSide) -> AudioDevice? {
        [memory.usual[side], Self.builtIn[side]].lazy.compactMap { $0 }.compactMap { identifier in
            self.list.first { $0.uid == identifier && $0.has(side) && $0.name != self.device }
        }.first
    }

    // MARK: Checking

    @ObservationIgnored private var list: [AudioDevice] = []

    private func checkSoon() {
        checking?.cancel()
        checking = Task { [weak self, settling] in
            try? await Task.sleep(for: settling)
            if !Task.isCancelled { self?.check() }
        }
    }

    /// Reads what the Mac uses, and acts on what has changed.
    func check() {
        list = selection.devices()
        for side in SoundSide.allCases {
            if let taken = memory.taken[side] {
                if let device = find(taken.device, side) {
                    // Something else was picked: that stands.
                    if device.uid != current(side) { memory.taken[side] = nil }
                } else {
                    // Unplugged. macOS has picked something, but not always
                    // what it was.
                    memory.taken[side] = nil
                    restore(side)
                    if taken.isAutomatic, taken.device == automatic { pending.insert(side) }
                }
            }
            if pending.contains(side), let automatic { take(side, for: automatic, isAutomatic: true) }
            if memory.taken[side] == nil, let now = current(side),
                let other = list.first(where: { $0.uid == now }), other.name != device
            {
                memory.usual[side] = now
            }
        }
        let available = sides.filter { side in device.map { find($0, side) != nil } ?? false }
        let using = available.filter { side in device.flatMap { find($0, side) }?.uid == current(side) }
        let names = SoundSide.allCases.reduce(into: [SoundSide: String]()) { $0[$1] = target($1)?.name }
        if self.available != available { self.available = available }
        if self.using != using { self.using = using }
        if usualNames != names { usualNames = names }
    }

    private func find(_ name: String, _ side: SoundSide) -> AudioDevice? {
        list.first { $0.name == name && $0.has(side) }
    }

    private func current(_ side: SoundSide) -> String? {
        if let expected = expected[side] {
            if expected.until > .now { return expected.identifier }
            self.expected[side] = nil
        }
        return selection.current(side)
    }

    private func select(_ identifier: String, _ side: SoundSide) -> Bool {
        guard selection.select(identifier, for: side) else { return false }
        if settling > .zero {
            expected[side] = (identifier, .now + settling / 2)
            checkSoon()
        }
        return true
    }
}

extension AudioDevice {
    func has(_ side: SoundSide) -> Bool { (side == .input ? inputChannels : outputChannels) > 0 }
}
