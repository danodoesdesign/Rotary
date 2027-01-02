import Foundation
import OSLog

/// Knows how long the POP Phone's button is held. `ButtonHoldWatcher` is the
/// real one.
@MainActor
public protocol ButtonHolding: AnyObject {
    var isHeld: Bool { get }
    /// Listens to the phone until `stop`.
    func start(onChange: @escaping @MainActor () -> Void)
    /// Ends a hold too, without saying so.
    func stop()
    /// The button was pressed.
    func press()
    /// The phone says that it was let go.
    func letGoSignalled()
}

/// Listens to the POP Phone's microphone for its button being let go. While it
/// does, macOS shows the orange microphone dot.
@MainActor
public final class ButtonHoldWatcher: ButtonHolding {
    public var isHeld: Bool { isTapped || follower.isHeld }

    private var follower = ButtonFollower()
    /// Held only for a moment, for there is no telling for how long it is.
    private var isTapped = false
    private let devices: () -> [AudioDevice]
    private let ear: any SoundListening
    /// Between looks at what was heard, while the button is held.
    private let pause: Duration
    /// And while it isn't: a press reads what it missed.
    private let idlePause: Duration
    private let tapLasts: Duration
    private let clock = ContinuousClock()
    private let logger = Logger(subsystem: "org.example.review.Rotary", category: "button")

    private var onChange: (@MainActor () -> Void)?
    private var listening: Task<Void, Never>?
    /// The listening before that, which may still be opening the phone.
    private var former: Task<Void, Never>?
    private var tapping: Task<Void, Never>?
    /// Reads often for as long as the button is held.
    private var following: Task<Void, Never>?
    /// Whether sound is coming in.
    private(set) var isHearing = false
    private var pressedAt: ContinuousClock.Instant?
    /// Whether the phone is known to tell when it is let go. Some buttons say
    /// so at once, however long they are held.
    private var tellsLetGo = false

    /// A let-go this long after the press is a real one.
    static let realHold: Duration = .milliseconds(600)
    /// Without sound for this long, a hold can't be followed any more.
    static let patience: Duration = .milliseconds(500)
    /// And after this long, the microphone is opened again.
    static let longPatience: Duration = .seconds(3)

    public init(
        devices: @escaping () -> [AudioDevice] = AudioDeviceList.devices,
        ear: any SoundListening = AdapterEar(takesPrints: false), pause: Duration = .milliseconds(20),
        idlePause: Duration = .milliseconds(200), tapLasts: Duration = .milliseconds(60)
    ) {
        self.devices = devices
        self.ear = ear
        self.pause = pause
        self.idlePause = idlePause
        self.tapLasts = tapLasts
    }

    public func start(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        guard listening == nil else { return }
        listening = Task { [weak self, former] in
            await former?.value
            while !Task.isCancelled {
                await self?.listen()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    public func stop() {
        if let listening {
            listening.cancel()
            former = listening
        }
        listening = nil
        tapping?.cancel()
        following?.cancel()
        onChange = nil
        ear.stop()
        isHearing = false
        isTapped = false
        pressedAt = nil
        follower = ButtonFollower()
    }

    public func press() {
        guard onChange != nil else { return }
        // Pressed again, so it must have been let go.
        end()
        pressedAt = clock.now
        if isHearing {
            // The press itself may be in what hasn't been read yet.
            read()
            follower.press()
        }
        isTapped = !follower.isHeld
        onChange?()
        guard isTapped else { return follow() }
        tapping = Task { [weak self, tapLasts] in
            try? await Task.sleep(for: tapLasts)
            if !Task.isCancelled { self?.end() }
        }
    }

    public func letGoSignalled() {
        guard let pressedAt else { return }
        let held = clock.now - pressedAt
        logger.notice("the phone says it was let go after \(held / .milliseconds(1), privacy: .public) ms")
        if held >= Self.realHold { tellsLetGo = true }
        if tellsLetGo { end() }
    }

    private func end() {
        tapping?.cancel()
        guard isHeld else { return }
        logLength(isTapped ? "a quick press, or no sound to go by" : "ended without hearing it let go")
        isTapped = false
        follower.letGo()
        onChange?()
    }

    private func logLength(_ why: String) {
        guard let pressedAt else { return }
        let held = (clock.now - pressedAt) / .milliseconds(1)
        logger.notice("\(why, privacy: .public), \(Int(held)) ms after word of the press")
    }

    // MARK: Listening

    private func follow() {
        following?.cancel()
        following = Task { [weak self, pause] in
            while !Task.isCancelled, let self, follower.isHeld {
                look()
                try? await Task.sleep(for: pause)
            }
        }
    }

    /// Reads what there is, and gives up on a hold there is no sound for.
    private func look() {
        read()
        if clock.now - last.at > Self.patience, isHearing {
            isHearing = false
            end()
        }
    }

    private var last = (total: 0, at: ContinuousClock.now)

    private func listen() async {
        guard let phone = devices().first(where: { $0.name == PopPhoneIdentifier.audioDeviceName && $0.inputChannels > 0 }),
            await ear.requestAccess(), !Task.isCancelled
        else { return }
        let hasOpened = await ear.start(phone)
        defer {
            ear.stop()
            isHearing = false
        }
        guard hasOpened, !Task.isCancelled else { return }
        last = (0, clock.now)
        while !Task.isCancelled {
            look()
            if clock.now - last.at > Self.longPatience { return }
            // Still opening, it is worth being quick.
            try? await Task.sleep(for: isHearing ? idlePause : pause)
        }
    }

    private func read() {
        let heard = ear.heard
        guard heard.total != last.total else { return }
        // It starts from nothing again if the rate changes.
        let new = heard.total > last.total ? heard.total - last.total : heard.total
        last = (heard.total, clock.now)
        isHearing = true
        let was = follower.isHeld
        follower.hear(heard.steps.suffix(new))
        if was, !follower.isHeld, !isTapped {
            logLength("heard it let go")
            onChange?()
        }
    }
}
