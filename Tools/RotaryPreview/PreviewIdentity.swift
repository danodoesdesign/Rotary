import Foundation

/// The preview has its own name, settings, files and Karabiner rule, so it can
/// never be taken for the installed Rotary or change anything of its.
enum PreviewIdentity {
    static let name = "Rotary Preview"
    static let bundleIdentifier = "org.example.review.RotaryPreview"
    /// How its rule for the POP Phone's button starts.
    static let rulePrefix = "\(name), POP Phone:"
    /// When this copy was built and from what, so that an old one can be told
    /// from a new one. `nil` if it wasn't built by the script.
    static let build = Bundle.main.object(forInfoDictionaryKey: "RotaryPreviewBuild") as? String
    static let support = URL.applicationSupportDirectory.appending(path: name, directoryHint: .isDirectory)
}
