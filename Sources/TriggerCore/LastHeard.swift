import Foundation

/// A short tail of the latest transcript.
public struct HeardSnippet: Equatable, Sendable {
    public let text: String
    public let date: Date

    public init(text: String, date: Date) {
        self.text = text
        self.date = date
    }
}

/// Keeps only the tail of the latest transcript, publishes it at most a few times a second,
/// and forgets it shortly after the last update.
public struct LastHeardState: Sendable {
    public static let maxCharacters = 60
    public static let lifetime: TimeInterval = 30
    public static let minimumInterval: TimeInterval = 0.25

    public enum Decision: Equatable, Sendable {
        case published
        /// Held back by the throttle; call `flush(at:)` at this time.
        case deferred(until: Date)
        case ignored
    }

    public private(set) var snippet: HeardSnippet?
    private var pending: HeardSnippet?
    private var lastPublished: Date?

    public init() {}

    /// The last `maxCharacters` characters, with a leading ellipsis when cut.
    public static func tail(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxCharacters else { return trimmed }
        return "\u{2026}" + trimmed.suffix(maxCharacters - 1)
    }

    public mutating func receive(_ text: String, at now: Date) -> Decision {
        let tail = Self.tail(text)
        guard !tail.isEmpty else { return .ignored }
        let entry = HeardSnippet(text: tail, date: now)
        if let lastPublished, now.timeIntervalSince(lastPublished) < Self.minimumInterval {
            pending = entry
            return .deferred(until: lastPublished.addingTimeInterval(Self.minimumInterval))
        }
        publish(entry, at: now)
        return .published
    }

    /// Publishes a held-back update. Returns whether the snippet changed.
    public mutating func flush(at now: Date) -> Bool {
        guard let pending else { return false }
        publish(pending, at: now)
        return true
    }

    /// When the current snippet should be cleared.
    public var expiry: Date? { snippet?.date.addingTimeInterval(Self.lifetime) }

    /// Clears the snippet once it is `lifetime` old. Returns whether it was cleared.
    public mutating func expire(at now: Date) -> Bool {
        guard let expiry, now >= expiry, pending == nil else { return false }
        clear()
        return true
    }

    public mutating func clear() {
        snippet = nil
        pending = nil
        lastPublished = nil
    }

    private mutating func publish(_ entry: HeardSnippet, at now: Date) {
        snippet = entry
        pending = nil
        lastPublished = now
    }
}
