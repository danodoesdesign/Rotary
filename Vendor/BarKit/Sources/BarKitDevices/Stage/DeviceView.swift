import MetalKit
import QuartzCore

/// Draws a device's motion with Metal, in step with the display.
///
/// Its clock runs only while it can be seen: it stops when the menu closes or
/// another window covers it, and once nothing is changing. The shape goes too,
/// a moment later, and is built again when it can be seen again.
final class DeviceView: MTKView {
    /// Devices whose entrance has been shown since they last connected.
    private static var seen: Set<String> = []

    private var model: DeviceModel
    private var motion: DeviceMotion
    private var press: DevicePress
    private var isDark = false
    private(set) var shape: DeviceShape?
    /// The shape being built.
    private var building: Task<Void, Never>?
    /// Lets go of the shape, unless it is seen again first.
    private var leaving: Task<Void, Never>?
    /// How long it holds on for, so a menu can be closed and opened again.
    var linger = Duration.seconds(1)
    private var shadowTexture: (any MTLTexture)?
    private(set) var link: CADisplayLink?
    /// Whether it stands still once it has arrived, rather than turning on.
    private var rests = false
    /// Seconds this stage has spent on screen.
    private var clock: TimeInterval = 0
    private var lastFrame: TimeInterval?

    init(_ model: DeviceModel, isConnected: Bool, press: DevicePress = DevicePress(), reducesMotion: Bool) {
        self.model = model
        self.press = press
        motion = DeviceMotion(
            isConnected: isConnected, reducesMotion: reducesMotion, arrives: !Self.seen.contains(model.id))
        motion.press.settle(isHeld: press.isHeld)
        super.init(frame: .zero, device: nil)
        colorPixelFormat = DeviceRenderer.colourFormat
        depthStencilPixelFormat = DeviceRenderer.depthFormat
        sampleCount = DeviceRenderer.samples
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        layer?.isOpaque = false
        // Frames are asked for in `tick`, never by the view's own timer.
        isPaused = true
        enableSetNeedsDisplay = false
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("Not used from a nib")
    }

    override var isOpaque: Bool { false }

    /// Whether anybody could be looking. Tests, which have no screen, say so.
    lazy var isSeen: () -> Bool = { [weak self] in
        self?.window?.occlusionState.contains(.visible) == true
    }

    func show(
        _ model: DeviceModel, isConnected: Bool, press: DevicePress = DevicePress(), reducesMotion: Bool, isDark: Bool,
        rests: Bool = false
    ) {
        self.rests = rests
        let isNew = model.id != self.model.id
        self.model = model
        self.isDark = isDark
        if isNew { letGo() }
        if !isConnected { Self.seen.remove(model.id) }
        if !isConnected, !isSeen() {
            // Unplugged behind a closed menu: there is nobody to show it to.
            motion = DeviceMotion(isConnected: false, reducesMotion: reducesMotion, at: clock)
        }
        motion.setReducesMotion(reducesMotion, at: clock)
        motion.setConnected(isConnected, at: clock)
        follow(press)
        resume()
    }

    private func follow(_ press: DevicePress) {
        motion.press.seconds = model.button?.seconds ?? motion.press.seconds
        defer { self.press = press }
        if !isSeen() {
            // Pressed behind a closed menu: nobody wants to see it later.
            if press != self.press { motion.press.settle(isHeld: press.isHeld) }
        } else if press.count != self.press.count {
            if press.isHeld { motion.press.hold(at: clock) } else { motion.press.tap(at: clock) }
        } else if !press.isHeld {
            motion.press.letGo(at: clock)
        }
    }

    func loadShape() {
        guard shape == nil, building == nil else { return }
        let model = model
        building = Task { [weak self] in
            let shape = await Task.detached(priority: .userInitiated) {
                DeviceRenderer.shared?.shape(for: model)
            }.value
            guard !Task.isCancelled, let self else { return }
            building = nil
            self.shape = shape
            guard shape != nil else { return }
            device = DeviceRenderer.shared?.gpu
            resume()
        }
    }

    private func letGo() {
        building?.cancel()
        building = nil
        shape = nil
        shadowTexture = nil
        releaseDrawables()
    }

    /// Nobody can see it any more.
    private func leave() {
        guard leaving == nil else { return }
        leaving = Task { [weak self, linger] in
            try? await Task.sleep(for: linger)
            guard !Task.isCancelled, let self else { return }
            leaving = nil
            letGo()
        }
    }

    private func stay() {
        leaving?.cancel()
        leaving = nil
        loadShape()
    }

    // MARK: Frames

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        lastFrame = nil
        let centre = NotificationCenter.default
        centre.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        guard let window else { return leave() }
        centre.addObserver(
            self, selector: #selector(visibilityChanged), name: NSWindow.didChangeOcclusionStateNotification,
            object: window)
        let link = displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        resume()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        resume()
    }

    @objc private func visibilityChanged() {
        if isSeen() { resume() } else { leave() }
    }

    /// Draws at least one more frame, and more while anything is moving.
    private func resume() {
        link?.isPaused = false
        if isSeen() { stay() }
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard isSeen() else {
            // It carries on from here once it is seen again.
            lastFrame = nil
            link.isPaused = true
            leave()
            return
        }
        if shape == nil { stay() }
        link.isPaused = !advance(to: link.targetTimestamp)
        // The steady turn moves less than a pixel in a sixtieth of a second.
        // Anything quicker gets all the frames the display has.
        let range = motion.isSteady(at: clock) ? Self.steady : .default
        if link.preferredFrameRateRange != range { link.preferredFrameRateRange = range }
    }

    private static let steady = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)

    /// Draws the frame that will be seen at a moment.
    /// - Returns: Whether there is more to draw after it.
    func advance(to timestamp: TimeInterval) -> Bool {
        // Nothing moves until there is something to show, and a gap while the
        // menu was closed is not time the device spent moving.
        guard shape != nil else { return false }
        clock += lastFrame.map { min(max(timestamp - $0, 0), 0.05) } ?? 0
        draw()
        if motion.isConnected { Self.seen.insert(model.id) }
        let isMoving = motion.isMoving(at: clock) && !(rests && motion.isSteady(at: clock))
        lastFrame = isMoving ? timestamp : nil
        return isMoving
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let renderer = DeviceRenderer.shared, let shape, let pass = currentRenderPassDescriptor,
            let drawable = currentDrawable, let commands = renderer.queue.makeCommandBuffer()
        else { return }
        let (width, height) = (drawable.texture.width, drawable.texture.height)
        if shadowTexture?.width != max(width / 2, 1) || shadowTexture?.height != max(height / 2, 1) {
            shadowTexture = renderer.shadowTexture(width: width, height: height)
        }
        guard let shadowTexture else { return }
        renderer.draw(
            shape, DeviceScene(model: model, pose: motion.pose(at: clock), size: bounds.size, isDark: isDark),
            shadowTexture: shadowTexture, into: pass, with: commands)
        commands.present(drawable)
        commands.commit()
    }
}
