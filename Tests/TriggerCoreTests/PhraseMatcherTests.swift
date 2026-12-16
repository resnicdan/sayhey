import XCTest
@testable import TriggerCore

final class PhraseMatcherTests: XCTestCase {
    let skydive = Trigger.skydive()
    lazy var matcher = PhraseMatcher(triggers: [skydive])

    private func trigger(_ phrase: String, alternates: [String] = []) -> Trigger {
        Trigger(phrase: phrase, action: .pressShortcut(Hotkey(keyCode: 2, modifierFlags: Hotkey.command)), alternates: alternates)
    }

    // MARK: Positive

    func testMatchesSeededSkydivePhrase() {
        for text in ["Hey Skydive", "hey skydive", "Hey, Skydive.", "HEY SKYDIVE", "Hey Skydive open my notes"] {
            XCTAssertEqual(matcher.match(text)?.id, skydive.id, text)
        }
    }

    func testWakeWordFamily() {
        for text in ["Hay Skydive", "Hi Skydive", "hei skydive", "heh skydive"] {
            XCTAssertEqual(matcher.match(text)?.id, skydive.id, text)
        }
    }

    func testWordBoundariesInTranscript() {
        for text in ["hey sky dive", "Hey sky-dive", "hey Sky Dive"] {
            XCTAssertEqual(matcher.match(text)?.id, skydive.id, text)
        }
    }

    func testWordBoundariesInPhrase() {
        let spaced = trigger("Hey Sky Dive")
        let m = PhraseMatcher(triggers: [spaced])
        XCTAssertEqual(m.match("hey skydive")?.id, spaced.id)
        XCTAssertEqual(m.match("hey sky dive")?.id, spaced.id)
    }

    func testSeededMisHearing() {
        XCTAssertEqual(matcher.match("hey skydived")?.id, skydive.id)
    }

    func testMatchesInsideLongerSpeech() {
        XCTAssertEqual(matcher.match("okay so hey skydive what's up")?.id, skydive.id)
        XCTAssertEqual(matcher.match("um Hey Skydive")?.id, skydive.id)
        XCTAssertEqual(matcher.match("hey hey skydive")?.id, skydive.id)
    }

    func testPhraseWithoutWakeWord() {
        let t = trigger("Open Sesame")
        let m = PhraseMatcher(triggers: [t])
        XCTAssertEqual(m.match("please open sesame now")?.id, t.id)
        XCTAssertEqual(m.match("open sesa me")?.id, t.id)
        XCTAssertNil(m.match("hey sesame"))
        XCTAssertNil(m.match("opened sesame"))
    }

    func testNonHeyWakeWordIsLiteral() {
        let t = trigger("Okay Computer")
        let m = PhraseMatcher(triggers: [t])
        XCTAssertEqual(m.match("okay computer")?.id, t.id)
        XCTAssertNil(m.match("hey computer"))
    }

    func testDigitsInPhrase() {
        let t = trigger("Hey R2D2")
        XCTAssertEqual(PhraseMatcher(triggers: [t]).match("hi r2 d2")?.id, t.id)
    }

    // MARK: Negative

    func testIgnoresNameWithoutWakeWord() {
        for text in ["Skydive", "I love skydiving", "skydive hey", "call skydive", "sky dive"] {
            XCTAssertNil(matcher.match(text), text)
        }
    }

    func testIgnoresOtherWordsInBetween() {
        for text in ["hey there skydive", "hey call skydive", "hey, um, skydive", "hey the sky dive"] {
            XCTAssertNil(matcher.match(text), text)
        }
    }

    func testIgnoresPartialAndLongerWords() {
        for text in ["hey", "hey sky", "hey skydiving", "hey sky diving", "hey skydives", "heyday skydive",
                     "they skydive", "hey skyd", ""] {
            XCTAssertNil(matcher.match(text), text)
        }
    }

    func testSingleWakeWordPhraseIsLiteral() {
        let t = trigger("Hey")
        let m = PhraseMatcher(triggers: [t])
        XCTAssertEqual(m.match("hey")?.id, t.id)
        XCTAssertNil(m.match("hi"))
    }

    func testEmptyPhraseNeverMatches() {
        let m = PhraseMatcher(triggers: [trigger("  ,  ", alternates: ["hey skydive"])])
        XCTAssertTrue(m.isEmpty)
        XCTAssertNil(m.match("hey skydive"))
        XCTAssertNil(m.match(""))
    }

    func testNoTriggers() {
        let m = PhraseMatcher(triggers: [])
        XCTAssertTrue(m.isEmpty)
        XCTAssertNil(m.match("hey skydive"))
        XCTAssertEqual(m.contextualStrings, [])
    }

    // MARK: Alternates

    func testAlternates() {
        let t = trigger("Hey Nova", alternates: ["Hey Noah va", "Hey Nover"])
        let m = PhraseMatcher(triggers: [t])
        for text in ["hey nova", "hey noah va", "hi nover", "hey noahva"] {
            XCTAssertEqual(m.match(text)?.id, t.id, text)
        }
        XCTAssertNil(m.match("hey noah"))
    }

    func testAlternateWithoutWakeWord() {
        let t = trigger("Hey Nova", alternates: ["Supernova"])
        let m = PhraseMatcher(triggers: [t])
        XCTAssertEqual(m.match("supernova")?.id, t.id)
        XCTAssertEqual(m.match("super nova")?.id, t.id)
        XCTAssertNil(m.match("super"))
        XCTAssertNil(m.match("supernovas"))
    }

    func testBlankAlternatesIgnored() {
        let t = trigger("Hey Nova", alternates: ["", "  ", "!!"])
        XCTAssertEqual(PhraseMatcher(triggers: [t]).match("hey nova")?.id, t.id)
    }

    // MARK: Ordering and multiple triggers

    func testMultipleTriggers() {
        let notes = trigger("Hey Notes")
        let m = PhraseMatcher(triggers: [skydive, notes])
        XCTAssertEqual(m.match("hey notes")?.id, notes.id)
        XCTAssertEqual(m.match("hey skydive")?.id, skydive.id)
        XCTAssertNil(m.match("hey nothing"))
    }

    func testEarliestMatchWins() {
        let notes = trigger("Hey Notes")
        let m = PhraseMatcher(triggers: [skydive, notes])
        XCTAssertEqual(m.match("hey notes then hey skydive")?.id, notes.id)
        XCTAssertEqual(m.match("hey skydive then hey notes")?.id, skydive.id)
    }

    func testLongestWinsAtSameStart() {
        let short = trigger("Hey Sky")
        let long = trigger("Hey Sky Lab")
        let m = PhraseMatcher(triggers: [short, long])
        XCTAssertEqual(m.match("hey sky lab")?.id, long.id)
        XCTAssertEqual(m.match("hey sky")?.id, short.id)
        XCTAssertEqual(m.match("hey sky high")?.id, short.id)
    }

    func testListOrderBreaksExactTies() {
        let first = trigger("Hey Echo")
        let second = trigger("Hi Echo")
        XCTAssertEqual(PhraseMatcher(triggers: [first, second]).match("hey echo")?.id, first.id)
        XCTAssertEqual(PhraseMatcher(triggers: [second, first]).match("hey echo")?.id, second.id)
    }

    func testChecksAlternativeTranscriptsInOrder() {
        let notes = trigger("Hey Notes")
        let m = PhraseMatcher(triggers: [skydive, notes])
        XCTAssertEqual(m.firstMatch(in: ["hey sky diver", "hey skydive"])?.id, skydive.id)
        XCTAssertEqual(m.firstMatch(in: ["hey notes", "hey skydive"])?.id, notes.id)
        XCTAssertNil(m.firstMatch(in: ["hey sky diver", "hay notice"]))
        XCTAssertNil(m.firstMatch(in: []))
    }

    // MARK: Contextual strings

    func testContextualStrings() {
        let notes = trigger("Hey Notes", alternates: ["Hey Knots"])
        let m = PhraseMatcher(triggers: [skydive, notes, trigger("Open Sesame")])
        XCTAssertEqual(m.contextualStrings, ["Hey Skydive", "Skydive", "Hey Notes", "Notes", "Open Sesame"])
    }

    func testContextualStringsDeduplicateAndSkipEmpty() {
        let m = PhraseMatcher(triggers: [trigger("Hey Nova"), trigger("hi nova"), trigger("")])
        XCTAssertEqual(m.contextualStrings, ["Hey Nova", "Nova", "hi nova"])
    }

    // MARK: Tokens and keys

    func testTokens() {
        XCTAssertEqual(Phrase.tokens("Hey, Sky-Dive!"), ["hey", "sky", "dive"])
        XCTAssertEqual(Phrase.tokens("  "), [])
        XCTAssertEqual(Phrase.words("Hey, Sky-Dive!"), ["Hey", "Sky", "Dive"])
    }

    func testSpellings() {
        XCTAssertEqual(PhraseMatcher.spellings("Hey Skydive"), PhraseMatcher.spellings("hi sky dive"))
        XCTAssertTrue(PhraseMatcher.spellings("HeySkydive").isSubset(of: PhraseMatcher.spellings("Hey Skydive")))
        XCTAssertTrue(PhraseMatcher.spellings("Hey Skydive").isDisjoint(with: PhraseMatcher.spellings("Skydive")))
        XCTAssertEqual(PhraseMatcher.spellings("Open Sesame"), ["opensesame"])
        XCTAssertEqual(PhraseMatcher.spellings("..."), [])
    }

    func testSpellingsAgreeWithMatcher() {
        // "HeySkydive" and "Hey Skydive" share a spelling, and the matcher fires both on the same speech.
        let joined = trigger("HeySkydive")
        let spaced = trigger("Hey Skydive")
        XCTAssertEqual(PhraseMatcher(triggers: [joined]).match("hey skydive")?.id, joined.id)
        XCTAssertEqual(PhraseMatcher(triggers: [spaced]).match("hey skydive")?.id, spaced.id)
    }
}
