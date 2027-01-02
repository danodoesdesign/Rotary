import Foundation
import OSLog

/// The identifiers an app is known by: its display name, bundle identifier,
/// log subsystem, support folder, and repository. The bundle identifier and
/// log subsystem are installed contracts; changing them in a shipped app would
/// lose its preferences and its login item, so an app spells them once here
/// and every service takes the identity as a parameter.
public struct AppIdentity: Sendable, Hashable {
    /// The product name, shown in the menu bar label and in copy.
    public var name: String
    public var bundleIdentifier: String
    /// The `Logger` subsystem; defaults to the bundle identifier.
    public var logSubsystem: String
    /// Folder under Application Support for user-editable files; defaults to
    /// the product name.
    public var supportDirectoryName: String
    /// The GitHub repository, for issue links. Optional so a private app
    /// without one can still use the kit.
    public var repositoryURL: URL?

    public init(
        name: String,
        bundleIdentifier: String,
        logSubsystem: String? = nil,
        supportDirectoryName: String? = nil,
        repositoryURL: URL? = nil
    ) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.logSubsystem = logSubsystem ?? bundleIdentifier
        self.supportDirectoryName = supportDirectoryName ?? name
        self.repositoryURL = repositoryURL
    }

    /// A logger in this app's subsystem.
    public func logger(category: String) -> Logger {
        Logger(subsystem: logSubsystem, category: category)
    }

    /// `~/Library/Application Support/<supportDirectoryName>`. The folder is
    /// not created; callers that write to it do that.
    public var supportDirectoryURL: URL {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support")
        return support.appending(path: supportDirectoryName)
    }

    /// A new-issue link on the repository with a form template and its fields
    /// prefilled, so a user can report something with the details already in
    /// place. `fields` are the template's input identifiers; they are added in
    /// key order so the link is stable. `nil` when the app has no repository.
    public func issueURL(template: String, title: String, fields: [String: String] = [:]) -> URL? {
        guard let repositoryURL else { return nil }
        var components = URLComponents(url: repositoryURL.appending(path: "issues/new"), resolvingAgainstBaseURL: false)
        var items = [
            URLQueryItem(name: "template", value: template),
            URLQueryItem(name: "title", value: title),
        ]
        items += fields.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        components?.queryItems = items
        return components?.url
    }

    /// The same app under a `.preview` bundle identifier (and log subsystem,
    /// when it followed the bundle identifier), so previews and render tools
    /// never touch the installed app's preferences or login item.
    public var previewIdentity: AppIdentity {
        var preview = self
        preview.bundleIdentifier = bundleIdentifier + ".preview"
        if logSubsystem == bundleIdentifier {
            preview.logSubsystem = preview.bundleIdentifier
        }
        return preview
    }
}
