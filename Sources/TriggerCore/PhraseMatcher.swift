import Foundation

/// Text normalization shared by matching and validation.
public enum Phrase {
    /// Words that may open a phrase; any of them matches the one the phrase starts with.
    public static let wakeWords: Set<String> = ["hey", "hay", "hi", "hei", "heh"]

    /// Lowercased letter/digit runs; punctuation and hyphens split words.
    public static func tokens(_ text: String) -> [String] {
        words(text.lowercased())
    }

    /// Letter/digit runs with their original case.
    public static func words(_ text: String) -> [String] {
        let spaced = text.replacingOccurrences(of: "-", with: " ")
        let kept = spaced.unicodeScalars.map { scalar -> Character in
            CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar)
                ? Character(scalar) : " "
        }
        return String(kept).split(separator: " ").map(String.init)
    }

    /// Whether the phrase opens with a wake word followed by at least one more word.
    public static func startsWithWakeWord(_ tokens: [String]) -> Bool {
        tokens.count >= 2 && wakeWords.contains(tokens[0])
    }
}

/// Finds trigger phrases in recognizer transcripts.
///
/// A phrase matches when its words appear consecutively in the transcript. Word boundaries are
/// ignored inside the phrase ("skydive" == "sky dive"), but the match must start and end on
/// word boundaries. A leading wake word matches any word in `Phrase.wakeWords`.
public struct PhraseMatcher: Sendable {
    struct Form: Sendable {
        let wake: Bool
        let body: String
    }

    struct Compiled: Sendable {
        let trigger: Trigger
        let forms: [Form]
    }

    let compiled: [Compiled]
    /// Biases the recognizer toward the phrases and the names in them.
    public let contextualStrings: [String]

    public init(triggers: [Trigger]) {
        var compiled: [Compiled] = []
        var context: [String] = []
        var seen = Set<String>()
        func addContext(_ words: [String]) {
            let text = words.joined(separator: " ")
            guard !text.isEmpty, seen.insert(text.lowercased()).inserted else { return }
            context.append(text)
        }
        for trigger in triggers {
            let forms = ([trigger.phrase] + trigger.alternates).compactMap(PhraseMatcher.form)
            guard !forms.isEmpty, !Phrase.tokens(trigger.phrase).isEmpty else { continue }
            compiled.append(Compiled(trigger: trigger, forms: forms))
            let words = Phrase.words(trigger.phrase)
            addContext(words)
            if Phrase.startsWithWakeWord(words.map { $0.lowercased() }) {
                addContext(Array(words.dropFirst()))
            }
        }
        self.compiled = compiled
        self.contextualStrings = context
    }

    public var isEmpty: Bool { compiled.isEmpty }

    /// The joined word sequences the matcher accepts for `text`. Two texts sharing a spelling
    /// match the same speech; one spelling being a prefix of another fires on partial results.
    public static func spellings(_ text: String) -> Set<String> {
        guard let form = form(text) else { return [] }
        return form.wake ? Set(Phrase.wakeWords.map { $0 + form.body }) : [form.body]
    }

    static func form(_ text: String) -> Form? {
        let tokens = Phrase.tokens(text)
        guard !tokens.isEmpty else { return nil }
        if Phrase.startsWithWakeWord(tokens) {
            return Form(wake: true, body: tokens.dropFirst().joined())
        }
        return Form(wake: false, body: tokens.joined())
    }

    /// The trigger whose phrase starts earliest in the text; the longest wins a tie, then list order.
    public func match(_ text: String) -> Trigger? {
        let words = Phrase.tokens(text)
        for start in words.indices {
            var best: (trigger: Trigger, end: Int)?
            for entry in compiled {
                for form in entry.forms {
                    guard let end = PhraseMatcher.end(of: form, in: words, at: start) else { continue }
                    if best == nil || end > best!.end { best = (entry.trigger, end) }
                }
            }
            if let best { return best.trigger }
        }
        return nil
    }

    /// Checks each alternative transcription in order.
    public func firstMatch(in transcripts: [String]) -> Trigger? {
        for text in transcripts {
            if let trigger = match(text) { return trigger }
        }
        return nil
    }

    /// Index just past the form when it matches at `start`.
    static func end(of form: Form, in words: [String], at start: Int) -> Int? {
        var index = start
        if form.wake {
            guard Phrase.wakeWords.contains(words[start]) else { return nil }
            index += 1
        }
        var joined = ""
        while index < words.count {
            joined += words[index]
            index += 1
            if joined == form.body { return index }
            if !form.body.hasPrefix(joined) { return nil }
        }
        return nil
    }
}
