import Foundation

/// Persists triggers as JSON in UserDefaults.
public final class TriggerStore {
    public static let currentVersion = 2

    private let defaults: UserDefaults
    public let key: String

    public init(defaults: UserDefaults = .standard, key: String = "triggers") {
        self.defaults = defaults
        self.key = key
    }

    /// Key holding a copy of data that could not be read in full. Later copies go under
    /// numbered keys, so an earlier copy is never overwritten.
    public var unreadableKey: String { key + ".unreadable" }
    public static let maxBackups = 5

    func backupKey(_ index: Int) -> String {
        index == 0 ? unreadableKey : "\(unreadableKey).\(index + 1)"
    }

    /// Saved copies of unreadable data, oldest first.
    public func backups() -> [Any] {
        (0..<Self.maxBackups).compactMap { defaults.object(forKey: backupKey($0)) }
    }

    struct Header: Decodable {
        var version: Int?
    }

    /// Version 1, the only legacy format that is migrated.
    static let legacyVersion = 1

    struct Stored<Entry: Decodable>: Decodable {
        var version: Int
        var triggers: [Lossy<Entry>]
    }

    struct Saved: Encodable {
        var version: Int
        var triggers: [Trigger]
    }

    /// Decodes one entry, or nothing if that entry is malformed.
    struct Lossy<Value: Decodable>: Decodable {
        let value: Value?

        init(from decoder: Decoder) throws {
            value = try? Value(from: decoder)
        }
    }

    /// A version 1 trigger: an explicit shortcut, or a flag to follow Skydive's own shortcut.
    struct LegacyTrigger: Decodable {
        let id: UUID
        let phrase: String
        let shortcut: Hotkey?
        let usesSkydiveShortcut: Bool
        let isEnabled: Bool
        let alternates: [String]

        private enum CodingKeys: String, CodingKey {
            case id, phrase, shortcut, usesSkydiveShortcut, isEnabled, alternates
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            phrase = try c.decode(String.self, forKey: .phrase)
            shortcut = try? c.decodeIfPresent(Hotkey.self, forKey: .shortcut)
            usesSkydiveShortcut = (try? c.decodeIfPresent(Bool.self, forKey: .usesSkydiveShortcut)) ?? false
            isEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? true
            alternates = (try? c.decodeIfPresent([String].self, forKey: .alternates)) ?? []
        }

        /// Following Skydive's shortcut becomes opening Skydive; an explicit shortcut stays a shortcut.
        var migrated: Trigger {
            Trigger(
                id: id,
                phrase: phrase,
                action: usesSkydiveShortcut ? .openApp(.skydive) : .pressShortcut(shortcut),
                isEnabled: isEnabled,
                alternates: alternates)
        }
    }

    /// Saved triggers. Seeds the defaults on first launch and whenever the saved data can't be
    /// used, after keeping a copy of it. Data from a newer or unknown version (missing, zero or
    /// negative) is backed up and left in place; the defaults are used without saving.
    public func load() -> [Trigger] {
        guard let raw = defaults.object(forKey: key) else { return seed() }
        guard let data = raw as? Data,
              let header = try? JSONDecoder().decode(Header.self, from: data)
        else {
            backUp(raw)
            return seed()
        }
        guard let version = header.version, (Self.legacyVersion...Self.currentVersion).contains(version) else {
            backUp(raw)
            return Self.defaultTriggers()
        }
        guard let (decoded, total) = decode(data, version: version) else {
            backUp(raw)
            return seed()
        }
        if decoded.count < total { backUp(raw) }
        if decoded.isEmpty && total > 0 { return seed() }
        var seen = Set<UUID>()
        return decoded.filter { seen.insert($0.id).inserted }
    }

    /// The readable triggers and the number of stored entries. Version 1 is migrated.
    private func decode(_ data: Data, version: Int) -> ([Trigger], Int)? {
        let decoder = JSONDecoder()
        if version == Self.legacyVersion {
            guard let stored = try? decoder.decode(Stored<LegacyTrigger>.self, from: data) else { return nil }
            return (stored.triggers.compactMap { $0.value?.migrated }, stored.triggers.count)
        }
        guard let stored = try? decoder.decode(Stored<Trigger>.self, from: data) else { return nil }
        return (stored.triggers.compactMap(\.value), stored.triggers.count)
    }

    /// Stores `raw` in the first free backup slot, unless an identical copy is already kept.
    private func backUp(_ raw: Any) {
        for index in 0..<Self.maxBackups {
            let slot = backupKey(index)
            guard let existing = defaults.object(forKey: slot) else {
                defaults.set(raw, forKey: slot)
                return
            }
            if (existing as AnyObject).isEqual(raw) { return }
        }
    }

    public func save(_ triggers: [Trigger]) {
        let stored = Saved(version: Self.currentVersion, triggers: triggers)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(stored) else { return }
        defaults.set(data, forKey: key)
    }

    public static func defaultTriggers() -> [Trigger] { [.skydive()] }

    private func seed() -> [Trigger] {
        let triggers = Self.defaultTriggers()
        save(triggers)
        return triggers
    }
}
