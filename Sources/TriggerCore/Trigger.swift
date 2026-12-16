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

/// What a trigger does when its phrase is heard. Either case may still be incomplete while
/// the user is choosing; validation reports that.
public enum TriggerAction: Equatable, Hashable, Codable, Sendable {
    /// Opens the app, the same as clicking its Dock icon.
    case openApp(AppTarget?)
    /// Presses a keyboard shortcut. Needs macOS's permission to press keys.
    case pressShortcut(Hotkey?)

    public enum Kind: String, CaseIterable, Sendable {
        case openApp, pressShortcut
    }

    public var kind: Kind {
        switch self {
        case .openApp: return .openApp
        case .pressShortcut: return .pressShortcut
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
        }
    }

    private enum CodingKeys: String, CodingKey { case type, app, shortcut }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case Kind.openApp.rawValue:
            self = .openApp(try? c.decodeIfPresent(AppTarget.self, forKey: .app))
        case Kind.pressShortcut.rawValue:
            self = .pressShortcut(try? c.decodeIfPresent(Hotkey.self, forKey: .shortcut))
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
        }
    }
}

/// A complete action, ready to perform.
public enum ReadyAction: Equatable, Sendable {
    case openApp(AppTarget)
    case pressShortcut(Hotkey)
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
