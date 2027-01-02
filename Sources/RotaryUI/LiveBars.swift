import AppKit
import MenuBarUI
import RotaryCore
import SwiftUI

/// The moving bars of the waveform. They draw themselves: a change of state in
/// SwiftUI twenty times a second would lay out the whole menu as often.
///
/// Their clock runs only while a device is there and they can be seen, and
/// they are drawn again only if they look different.
struct LiveBars: NSViewRepresentable {
    let model: RotaryModel
    /// Whether the device's sound is coming in.
    @Binding var isLive: Bool

    func makeNSView(context: Context) -> LiveBarsView { LiveBarsView() }

    func updateNSView(_ view: LiveBarsView, context: Context) {
        view.level = { model.deviceLevel }
        view.listens = { model.isHearing }
        view.onLive = { isLive = $0 }
        view.onVisible = { $0 ? model.waveformAppeared() : model.waveformDisappeared() }
        view.setAccessibilityLabel("\(model.deviceName) audio level")
        view.follow(model.isConnected ? model.device : nil)
    }

    static func dismantleNSView(_ view: LiveBarsView, coordinator: ()) { view.end() }
}

@MainActor
final class LiveBarsView: NSView {
    var level: () -> Float = { 0 }
    var listens: () -> Bool = { false }
    var onLive: (Bool) -> Void = { _ in }
    var onVisible: (Bool) -> Void = { _ in }
    lazy var isSeen: () -> Bool = { [weak self] in self?.window?.occlusionState.contains(.visible) ?? false }

    /// Recent levels, newest last.
    private(set) var samples: [Float] = []
    private var smoothed: Float = 0
    private var isLive = false
    private(set) var isVisible = false
    private var device: ChosenDevice?
    private(set) var clock: Timer?

    private static let sampleInterval: TimeInterval = 0.05
    /// Bars we keep: enough for the track plus slack for wider layouts.
    private static let capacity = 80
    /// Release per tick once the level drops, ≈250 ms to fade a peak.
    private static let release: Float = 0.85

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: MenuTheme.Bar.rowHeight)
    }

    // MARK: When to run

    /// Draws this device, or none that is there.
    func follow(_ device: ChosenDevice?) {
        if device != self.device {
            self.device = device
            forget()
        }
        sync()
    }

    func end() {
        device = nil
        NotificationCenter.default.removeObserver(self)
        isSeen = { false }
        visibilityChanged()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let centre = NotificationCenter.default
        centre.removeObserver(self)
        if let window {
            centre.addObserver(
                self, selector: #selector(visibilityChanged), name: NSWindow.didChangeOcclusionStateNotification,
                object: window)
        }
        visibilityChanged()
    }

    @objc func visibilityChanged() {
        let isVisible = isSeen()
        guard isVisible != self.isVisible else { return }
        self.isVisible = isVisible
        onVisible(isVisible)
        if !isVisible { forget() }
        sync()
    }

    private func sync() {
        guard isVisible, device != nil else {
            clock?.invalidate()
            clock = nil
            return setLive(false)
        }
        guard clock == nil else { return }
        let clock = Timer(timeInterval: Self.sampleInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.tick() }
        }
        clock.tolerance = Self.sampleInterval / 5
        // Common, so that an open menu doesn't stop it.
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
    }

    private func setLive(_ isLive: Bool) {
        guard isLive != self.isLive else { return }
        self.isLive = isLive
        needsDisplay = true
        // It may be SwiftUI that is updating this view.
        Task { [weak self] in
            guard let self else { return }
            onLive(self.isLive)
        }
    }

    private func forget() {
        samples = []
        smoothed = 0
        needsDisplay = true
    }

    /// Pulls the meter's latest level with instant attack and a soft release,
    /// and shifts it into the history.
    /// - Returns: Whether that looks any different.
    @discardableResult
    func tick() -> Bool {
        setLive(listens())
        let before = samples
        smoothed = isLive ? max(DeviceWaveformView.exaggerate(level()), smoothed * Self.release) : 0
        // Too small to see, and it would never quite reach nothing.
        if smoothed < 0.001 { smoothed = 0 }
        samples.append(smoothed)
        if samples.count > Self.capacity { samples.removeFirst(samples.count - Self.capacity) }
        let isChanged = smoothed > 0 || before.contains { $0 > 0 }
        if isChanged { needsDisplay = true }
        return isChanged
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard isLive else { return }
        let tint = NSColor.controlAccentColor
        let bars = LevelHistoryBars.bars(for: samples, in: bounds.size)
        for (isSilent, colour) in [(true, tint.withAlphaComponent(0.28)), (false, tint)] {
            colour.setFill()
            for bar in bars where bar.isSilent == isSilent {
                let radius = min(bar.rect.width, bar.rect.height) / 2
                NSBezierPath(roundedRect: bar.rect, xRadius: radius, yRadius: radius).fill()
            }
        }
    }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityValue() -> Any? { isLive ? "\(Int(smoothed * 100)) percent" : "Not listening" }
}
