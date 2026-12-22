import Foundation

/// An app to open, by bundle identifier, with the name shown in Settings.
public struct AppTarget: Equatable, Hashable, Codable, Sendable {
    public var bundleID: String
    public var name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }

    /// Whether there is a bundle identifier to open.
    public var isComplete: Bool {
        !bundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public static let skydive = AppTarget(bundleID: "com.openai.sky.dive", name: "Skydive")

    private enum CodingKeys: String, CodingKey { case bundleID, name }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try c.decode(String.self, forKey: .bundleID)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? bundleID
    }
}

/// A link to hand to macOS, which opens it in whichever app handles it.
public enum LinkTarget {
    /// Schemes never opened.
    public static let blockedSchemes: Set<String> = ["file", "javascript", "data"]

    /// The link to open, or nil unless the trimmed text has a scheme, something after it, and
    /// the scheme is not blocked.
    public static func url(_ text: String?) -> URL? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colon = trimmed.firstIndex(of: ":"),
              let url = URL(string: trimmed),
              let scheme = url.scheme, !scheme.isEmpty,
              scheme.count == trimmed.distance(from: trimmed.startIndex, to: colon),
              !blockedSchemes.contains(scheme.lowercased())
        else { return nil }
        let rest = trimmed[trimmed.index(after: colon)...].drop(while: { $0 == "/" })
        return rest.isEmpty ? nil : url
    }

    /// A short name for the link: the host for web links, otherwise the scheme.
    public static func label(_ url: URL) -> String {
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty {
            return host
        }
        return scheme.isEmpty ? url.absoluteString : scheme
    }
}

/// What a trigger does when its phrase is heard. Any case may still be incomplete while
/// the user is choosing; validation reports that.
public enum TriggerAction: Equatable, Hashable, Codable, Sendable {
    /// Opens the app, the same as clicking its Dock icon.
    case openApp(AppTarget?)
    /// Presses a keyboard shortcut. Needs macOS's permission to press keys.
    case pressShortcut(Hotkey?)
    /// Opens a link, as typed by the user. Needs no extra permission.
    case openLink(String?)

    public enum Kind: String, CaseIterable, Sendable {
        case openApp, pressShortcut, openLink
    }

    public var kind: Kind {
        switch self {
        case .openApp: return .openApp
        case .pressShortcut: return .pressShortcut
        case .openLink: return .openLink
        }
    }

    /// The action ready to perform, or nil when it is incomplete or invalid.
    public var ready: ReadyAction? {
        switch self {
        case .openApp(let app):
            guard let app, app.isComplete else { return nil }
            return .openApp(app)
        case .pressShortcut(let hotkey):
            guard let hotkey, hotkey.isValidShortcut else { return nil }
            return .pressShortcut(hotkey)
        case .openLink(let link):
            guard let url = LinkTarget.url(link) else { return nil }
            return .openLink(url)
        }
    }

    private enum CodingKeys: String, CodingKey { case type, app, shortcut, link }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case Kind.openApp.rawValue:
            self = .openApp(try? c.decodeIfPresent(AppTarget.self, forKey: .app))
        case Kind.pressShortcut.rawValue:
            self = .pressShortcut(try? c.decodeIfPresent(Hotkey.self, forKey: .shortcut))
        case Kind.openLink.rawValue:
            self = .openLink(try? c.decodeIfPresent(String.self, forKey: .link))
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown action \(other)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind.rawValue, forKey: .type)
        switch self {
        case .openApp(let app): try c.encodeIfPresent(app, forKey: .app)
        case .pressShortcut(let hotkey): try c.encodeIfPresent(hotkey, forKey: .shortcut)
        case .openLink(let link): try c.encodeIfPresent(link, forKey: .link)
        }
    }
}

/// A complete action, ready to perform.
public enum ReadyAction: Equatable, Sendable {
    case openApp(AppTarget)
    case pressShortcut(Hotkey)
    case openLink(URL)
}

/// A spoken phrase and what it does.
public struct Trigger: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var phrase: String
    public var action: TriggerAction
    public var isEnabled: Bool
    /// Other spellings the recognizer may produce for this phrase.
    public var alternates: [String]

    /// New triggers open an app, which needs no extra permission.
    public init(
        id: UUID = UUID(),
        phrase: String,
        action: TriggerAction = .openApp(nil),
        isEnabled: Bool = true,
        alternates: [String] = []
    ) {
        self.id = id
        self.phrase = phrase
        self.action = action
        self.isEnabled = isEnabled
        self.alternates = alternates
    }

    /// The trigger seeded on first launch.
    public static func skydive() -> Trigger {
        Trigger(phrase: "Hey Skydive", action: .openApp(.skydive), alternates: ["Hey Skydived"])
    }

    private enum CodingKeys: String, CodingKey {
        case id, phrase, action, isEnabled, alternates
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        phrase = try c.decode(String.self, forKey: .phrase)
        action = (try? c.decodeIfPresent(TriggerAction.self, forKey: .action)) ?? .openApp(nil)
        isEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? true
        alternates = (try? c.decodeIfPresent([String].self, forKey: .alternates)) ?? []
    }
}
