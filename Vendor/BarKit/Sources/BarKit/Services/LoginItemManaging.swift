import ServiceManagement

/// The "open at login" registration, behind a protocol so tests do not touch
/// the real service. Generic to any menu bar app that registers its main
/// bundle as a login item. Main-actor only: the registration is driven by
/// a settings switch and read back straight after, nothing crosses an actor.
@MainActor
public protocol LoginItemManaging {
    var isEnabled: Bool { get }
    func setEnabled(_ isEnabled: Bool) throws
}

/// The real registration through `SMAppService.mainApp`.
@MainActor
public struct SMAppServiceLoginItem: LoginItemManaging {
    public init() {}

    public var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    public func setEnabled(_ isEnabled: Bool) throws {
        if isEnabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

/// A login item that never registers anything and always reads as off, for
/// previews and render tools that must not touch the user's login items.
@MainActor
public struct NullLoginItem: LoginItemManaging {
    public init() {}

    public var isEnabled: Bool { false }

    public func setEnabled(_ isEnabled: Bool) throws {}
}
