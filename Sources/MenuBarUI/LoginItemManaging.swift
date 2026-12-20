import ServiceManagement

/// The "open at login" registration, behind a protocol so tests do not touch
/// the real service. Generic to any menu-bar app that registers its main bundle
/// as a login item.
public protocol LoginItemManaging: Sendable {
    var isEnabled: Bool { get }
    func setEnabled(_ isEnabled: Bool) throws
}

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
