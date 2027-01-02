import Foundation
import Security

// One connection per physical hold. No arguments for paths, filters or commands.
@objc(RotaryVoiceCapture) public protocol VoiceCapture {
    func start(_ reply: @escaping (Bool) -> Void)
    func stop()
    func check(_ reply: @escaping (Bool) -> Void)
}

@objc(RotaryVoiceReceiver) public protocol VoiceReceiver {
    func frame(_ report: Data)
    func finished(_ success: Bool)
}

public enum VoiceService {
    public static let name = "org.example.review.Rotary.RemoteCapture"

    // Both ends must be signed by the same Apple team, with distinct identifiers.
    public static func requirement(for identifier: String) -> String? {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
              team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil else { return nil }
        return "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
    }
}
