import Foundation

public enum TriggerIssue: Hashable, Sendable {
    case emptyPhrase
    /// The phrase or an alternate is only a wake word such as "Hey".
    case greetingOnly(String)
    /// The phrase or an alternate has fewer than `TriggerValidation.minimumCharacters` letters or
    /// digits, not counting a leading wake word.
    case tooShort(String)
    /// An earlier enabled trigger, named here, matches the same speech.
    case duplicatePhrase(String)
    /// An earlier enabled trigger, named here, starts with this one or this one starts with it.
    case overlapsPhrase(String)
    /// Open app is chosen but no app is.
    case missingApp
    case missingShortcut
    case invalidShortcut
    /// Open link is chosen but no link is entered.
    case missingLink
    /// The link has no scheme, nothing after its scheme, or a blocked scheme.
    case invalidLink
    /// Warning only: a one-word or short phrase.
    case shortPhrase(String)

    public var isError: Bool {
        if case .shortPhrase = self { return false }
        return true
    }

    public var message: String {
        switch self {
        case .emptyPhrase:
            return "Type a phrase to listen for."
        case .greetingOnly(let text):
            return "\(quoted(text)) is only a greeting. Add a name after it, like \(quoted("Hey Skydive"))."
        case .tooShort(let text):
            return "\(quoted(text)) is too short. Use at least \(TriggerValidation.minimumCharacters) letters or digits, not counting a greeting like \(quoted("Hey"))."
        case .duplicatePhrase(let other):
            return "\(quoted(other)) already listens for this phrase."
        case .overlapsPhrase(let other):
            return "This phrase and \(quoted(other)) start the same way, so the shorter one would fire before you finish the longer one."
        case .missingApp:
            return "Choose an app to open."
        case .missingShortcut:
            return "Choose a shortcut to press."
        case .invalidShortcut:
            return "This shortcut needs a modifier key (⌃ ⌥ ⇧ ⌘) or a function key."
        case .missingLink:
            return "Paste a link to open."
        case .invalidLink:
            return "That doesn\u{2019}t look like a link SayHey can open."
        case .shortPhrase(let text):
            return "\(quoted(text)) is short and can fire by accident. Two or more words, like \(quoted("Hey Skydive")), work best."
        }
    }

    private func quoted(_ text: String) -> String { "\u{201C}\(text)\u{201D}" }
}

public enum TriggerValidation {
    /// Phrases and alternates with fewer letters or digits than this, after any leading wake word,
    /// are errors.
    public static let minimumCharacters = 3
    /// One-word phrases, or those with fewer letters than this, get a warning.
    public static let minimumLetters = 6

    /// Issues per trigger id. Phrase rules apply to the phrase and every alternate. Conflicts are
    /// checked among enabled triggers and flagged on the later one; only error-free triggers claim
    /// their phrases, so a broken trigger never blocks a later valid one.
    public static func issues(_ triggers: [Trigger]) -> [UUID: [TriggerIssue]] {
        var result: [UUID: [TriggerIssue]] = [:]
        var claimed: [(phrase: String, spellings: Set<String>)] = []
        for trigger in triggers {
            var issues: [TriggerIssue] = []
            func add(_ issue: TriggerIssue) {
                if !issues.contains(issue) { issues.append(issue) }
            }
            var warning: TriggerIssue?

            let phraseTokens = Phrase.tokens(trigger.phrase)
            if phraseTokens.isEmpty { add(.emptyPhrase) }
            for text in [trigger.phrase] + trigger.alternates {
                let tokens = Phrase.tokens(text)
                guard !tokens.isEmpty else { continue }
                let display = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let letters = tokens.joined().count
                let afterWakeWord = Phrase.startsWithWakeWord(tokens) ? tokens.dropFirst().joined().count : letters
                if tokens.allSatisfy(Phrase.wakeWords.contains) {
                    add(.greetingOnly(display))
                } else if afterWakeWord < minimumCharacters {
                    add(.tooShort(display))
                } else if warning == nil, tokens.count == 1 || letters < minimumLetters {
                    warning = .shortPhrase(display)
                }
            }

            switch trigger.action {
            case .openApp(let app):
                if app?.isComplete != true { add(.missingApp) }
            case .pressShortcut(let hotkey):
                if let hotkey {
                    if !hotkey.isValidShortcut { add(.invalidShortcut) }
                } else {
                    add(.missingShortcut)
                }
            case .openLink(let link):
                if (link ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    add(.missingLink)
                } else if LinkTarget.url(link) == nil {
                    add(.invalidLink)
                }
            }

            if trigger.isEnabled && !phraseTokens.isEmpty {
                let mine = ([trigger.phrase] + trigger.alternates).reduce(into: Set<String>()) {
                    $0.formUnion(PhraseMatcher.spellings($1))
                }
                if let other = claimed.first(where: { !$0.spellings.isDisjoint(with: mine) }) {
                    add(.duplicatePhrase(other.phrase))
                } else if let other = claimed.first(where: { overlaps($0.spellings, mine) }) {
                    add(.overlapsPhrase(other.phrase))
                }
                if !issues.contains(where: \.isError) {
                    claimed.append((trigger.phrase.trimmingCharacters(in: .whitespacesAndNewlines), mine))
                }
            }

            if let warning { issues.append(warning) }
            if !issues.isEmpty { result[trigger.id] = issues }
        }
        return result
    }

    /// Whether a spelling in one set is a proper prefix of a spelling in the other.
    static func overlaps(_ a: Set<String>, _ b: Set<String>) -> Bool {
        for x in a {
            for y in b where x != y && (x.hasPrefix(y) || y.hasPrefix(x)) {
                return true
            }
        }
        return false
    }

    /// Enabled triggers without errors, in list order.
    public static func active(_ triggers: [Trigger]) -> [Trigger] {
        let issues = issues(triggers)
        return triggers.filter { trigger in
            trigger.isEnabled && !(issues[trigger.id] ?? []).contains(where: \.isError)
        }
    }

    /// Splits a comma- or newline-separated list, dropping blanks.
    public static func parseAlternates(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !Phrase.tokens($0).isEmpty }
    }
}
