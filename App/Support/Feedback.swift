import AppKit
import DeviceKit

/// "Report a Problem…" and "Request a Feature…". Glyo itself never sends anything (its only network call is
/// the update check): these build a filled-in GitHub issue or email and open it in the person's own browser
/// or Mail app, where they read it and press send.
enum Feedback {
    enum Kind {
        case problem
        case feature

        var title: String {
            switch self {
            case .problem: "Report a Problem"
            case .feature: "Request a Feature"
            }
        }
        /// The GitHub issue form in `.github/ISSUE_TEMPLATE/`.
        var template: String {
            switch self {
            case .problem: "bug.yml"
            case .feature: "feature.yml"
            }
        }
    }

    /// `https://github.com/<owner>/<repo>` from Info.plist (`GLYO_REPO_URL` in Config/Glyo.xcconfig).
    static var repositoryURL: String { info("GlyoRepositoryURL") ?? "https://github.com/ForeignerfromJupiter/glyo" }
    /// The address "Send by Email" uses (`GLYO_FEEDBACK_EMAIL`). Empty: the email button is hidden.
    static var email: String? { info("GlyoFeedbackEmail") }

    /// A filled-in GitHub issue form. Field names match the `id`s in the issue form files.
    static func gitHubURL(_ kind: Kind, summary: String, details: String, about: String?) -> URL? {
        var parts = URLComponents(string: repositoryURL + "/issues/new")
        var query = [URLQueryItem(name: "template", value: kind.template)]
        let title = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { query.append(URLQueryItem(name: "title", value: String(title.prefix(120)))) }
        switch kind {
        case .problem:
            query.append(URLQueryItem(name: "what-happened", value: details))
        case .feature:
            query.append(URLQueryItem(name: "idea", value: summary))
            query.append(URLQueryItem(name: "why", value: details))
        }
        if let about { query.append(URLQueryItem(name: "about", value: about)) }
        parts?.queryItems = query
        return parts?.url
    }

    /// A filled-in email in the person's own Mail app.
    static func emailURL(_ kind: Kind, summary: String, details: String, about: String?) -> URL? {
        guard let email else { return nil }
        let subject = "Glyo: " + (summary.isEmpty ? kind.title.lowercased() : String(summary.prefix(80)))
        var body = summary.isEmpty ? details : summary + "\n\n" + details
        if let about { body += "\n\n---\n" + about }
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = email
        parts.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body)]
        return parts.url
    }

    /// What's useful for fixing a problem, and nothing personal: versions, the Mac's model and chip,
    /// the mice Glyo sees, and whether Logi Options+ is running. Shown to the person before they send it.
    @MainActor
    static func aboutThisMac(devices: DeviceMonitor, optionsPlusRunning: Bool) -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var lines = [
            "Glyo \(version) (\(build))",
            "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            "Mac: \(sysctl("hw.model") ?? "unknown"), \(isAppleSilicon ? "Apple silicon" : "Intel")",
        ]
        let mice = devices.configurableDevices
        lines.append(mice.isEmpty ? "Mice: none detected"
                                  : "Mice: " + mice.map { "\($0.name) (\($0.connection.rawValue))" }.joined(separator: ", "))
        if optionsPlusRunning { lines.append("Logi Options+ is running") }
        return lines.joined(separator: "\n")
    }

    private static var isAppleSilicon: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
    }

    private static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func info(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.trimmingCharacters(in: .whitespaces).isEmpty, !value.hasPrefix("$(") else { return nil }
        return value
    }
}
