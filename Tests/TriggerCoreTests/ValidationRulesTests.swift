import XCTest
@testable import TriggerCore

final class ValidationRulesTests: XCTestCase {
    let cmdD = Hotkey(keyCode: 2, modifierFlags: Hotkey.command)

    private func t(_ phrase: String, alternates: [String] = [], shortcut: Hotkey? = nil, enabled: Bool = true) -> Trigger {
        Trigger(phrase: phrase, action: .pressShortcut(shortcut ?? cmdD), isEnabled: enabled, alternates: alternates)
    }

    private func issues(_ triggers: [Trigger], _ trigger: Trigger) -> [TriggerIssue] {
        TriggerValidation.issues(triggers)[trigger.id] ?? []
    }

    // MARK: Greeting-only and too short

    func testGreetingOnlyPhraseIsError() {
        for phrase in ["Hey", "hi", "Hay!", "Hey 🚀", "hey hey"] {
            let trigger = t(phrase)
            XCTAssertEqual(issues([trigger], trigger).first?.isError, true, phrase)
            XCTAssertTrue(issues([trigger], trigger).contains { if case .greetingOnly = $0 { return true }; return false }, phrase)
            XCTAssertEqual(TriggerValidation.active([trigger]), [], phrase)
        }
    }

    func testGreetingOnlyAlternateIsError() {
        for alternate in ["Hey", "hi"] {
            let trigger = t("Hey Skydive", alternates: [alternate])
            XCTAssertEqual(issues([trigger], trigger), [.greetingOnly(alternate)], alternate)
            XCTAssertEqual(TriggerValidation.active([trigger]), [], alternate)
        }
    }

    func testTooShortIsError() {
        let yo = t("Yo")
        XCTAssertEqual(issues([yo], yo), [.tooShort("Yo")])
        let alt = t("Hey Skydive", alternates: ["ok"])
        XCTAssertEqual(issues([alt], alt), [.tooShort("ok")])
        XCTAssertEqual(TriggerValidation.active([yo, alt]), [])
    }

    func testWakeWordDoesNotCountTowardTheMinimum() {
        for phrase in ["Hey X", "Hi Al", "hey, R2", "Hay-yo"] {
            let trigger = t(phrase)
            XCTAssertEqual(issues([trigger], trigger), [.tooShort(phrase)], phrase)
            XCTAssertEqual(TriggerValidation.active([trigger]), [], phrase)
        }
        let alt = t("Hey Skydive", alternates: ["Hey X"])
        XCTAssertEqual(issues([alt], alt), [.tooShort("Hey X")])
        XCTAssertEqual(TriggerValidation.active([alt]), [])
    }

    func testThreeCharactersAfterTheWakeWordIsEnough() {
        for phrase in ["Hey Zed", "Hi R2D", "Hey Al B"] {
            let trigger = t(phrase)
            XCTAssertFalse(issues([trigger], trigger).contains(where: \.isError), phrase)
        }
        let alt = t("Hey Skydive", alternates: ["Hey Sky"])
        XCTAssertFalse(issues([alt], alt).contains(where: \.isError))
    }

    func testOnlyALeadingWakeWordIsIgnored() {
        let trailing = t("Al Hey")
        XCTAssertFalse(issues([trailing], trailing).contains(where: \.isError), "a wake word later on still counts")
    }

    func testTooShortMessageExplainsTheGreeting() {
        XCTAssertTrue(TriggerIssue.tooShort("Hey X").message.contains("not counting a greeting"))
    }

    func testThreeCharactersIsEnoughForNoError() {
        let zed = t("Zed")
        XCTAssertFalse(issues([zed], zed).contains(where: \.isError))
        let r2 = t("R2D")
        XCTAssertFalse(issues([r2], r2).contains(where: \.isError))
    }

    func testShortWarningAppliesToAlternates() {
        let trigger = t("Hey Skydive", alternates: ["Skydiver"])
        XCTAssertEqual(issues([trigger], trigger), [.shortPhrase("Skydiver")])
        XCTAssertEqual(TriggerValidation.active([trigger]).count, 1)
    }

    func testBlankAlternatesAreIgnored() {
        let trigger = t("Hey Skydive", alternates: ["", "  ", "!!"])
        XCTAssertEqual(issues([trigger], trigger), [])
    }

    // MARK: Duplicates use the matcher's comparison

    func testJoinedAndSpacedPhrasesAreDuplicates() {
        let spaced = t("Hey Skydive")
        let joined = t("HeySkydive")
        XCTAssertEqual(issues([spaced, joined], joined), [.duplicatePhrase("Hey Skydive"), .shortPhrase("HeySkydive")])
        XCTAssertEqual(issues([joined, spaced], spaced), [.duplicatePhrase("HeySkydive")])
    }

    func testWakeWordVariantsAreDuplicates() {
        let a = t("Hey Skydive")
        let b = t("Hi Sky Dive")
        XCTAssertEqual(issues([a, b], b), [.duplicatePhrase("Hey Skydive")])
    }

    func testDistinctPhrasesAreNotDuplicates() {
        let a = t("Hey Skydive")
        let b = t("Skydive Now")
        XCTAssertEqual(issues([a, b], a), [])
        XCTAssertEqual(issues([a, b], b), [])
    }

    func testErroredTriggerDoesNotBlockValidDuplicate() {
        let broken = t("Hey Notes", shortcut: Hotkey(keyCode: 0, modifierFlags: 0))
        let valid = t("Hey Notes")
        XCTAssertEqual(issues([broken, valid], broken), [.invalidShortcut])
        XCTAssertEqual(issues([broken, valid], valid), [])
        XCTAssertEqual(TriggerValidation.active([broken, valid]).map(\.id), [valid.id])

        let missing = Trigger(phrase: "Hey Notes")
        XCTAssertEqual(TriggerValidation.active([missing, valid]).map(\.id), [valid.id])

        let badAlternate = t("Hey Notes", alternates: ["hi"])
        XCTAssertEqual(TriggerValidation.active([badAlternate, valid]).map(\.id), [valid.id])
    }

    func testFlaggedDuplicateDoesNotBlockAThird() {
        let a = t("Hey Notes")
        let b = t("Hey Notes", alternates: ["Hey Mail"])
        let c = t("Hey Mail")
        XCTAssertEqual(issues([a, b, c], b), [.duplicatePhrase("Hey Notes")])
        XCTAssertEqual(issues([a, b, c], c), [])
    }

    // MARK: Prefixes

    func testPrefixIsErrorOnLaterTrigger() {
        let sky = t("Hey Sky")
        let skyline = t("Hey Skyline")
        XCTAssertEqual(issues([sky, skyline], sky), [])
        XCTAssertEqual(issues([sky, skyline], skyline), [.overlapsPhrase("Hey Sky")])
        XCTAssertEqual(TriggerValidation.active([sky, skyline]).map(\.id), [sky.id])

        XCTAssertEqual(issues([skyline, sky], sky), [.overlapsPhrase("Hey Skyline")])
        XCTAssertEqual(TriggerValidation.active([skyline, sky]).map(\.id), [skyline.id])
    }

    func testPrefixAcrossWordsAndAlternates() {
        let notes = t("Hey Notes")
        let longer = t("Hey Note Saver")
        XCTAssertEqual(issues([notes, longer], longer), [.overlapsPhrase("Hey Notes")])

        let viaAlternate = t("Open Mail", alternates: ["Hey Skyline"])
        let sky = t("Hey Sky")
        XCTAssertEqual(issues([viaAlternate, sky], sky), [.overlapsPhrase("Open Mail")])
    }

    func testPrefixIgnoredForDisabledTrigger() {
        let sky = t("Hey Sky", enabled: false)
        let skyline = t("Hey Skyline")
        XCTAssertEqual(issues([sky, skyline], skyline), [])
    }

    func testNoPrefixWithinOneTrigger() {
        let trigger = t("Hey Skyline", alternates: ["Hey Skylines"])
        XCTAssertEqual(issues([trigger], trigger), [])
    }

    func testSeedHasNoIssues() {
        XCTAssertEqual(TriggerValidation.issues(TriggerStore.defaultTriggers()), [:])
    }
}

final class TriggerStoreSafetyTests: XCTestCase {
    var suiteName: String!
    var defaults: UserDefaults!
    var store: TriggerStore!

    override func setUp() {
        suiteName = "TriggerStoreSafetyTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        store = TriggerStore(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testFutureVersionIsKeptAndSeedUsed() {
        let future = Data(#"{"version":3,"triggers":[{"phrase":"Hey Notes","shape":"new"}],"extra":true}"#.utf8)
        defaults.set(future, forKey: store.key)
        XCTAssertEqual(store.load().map(\.phrase), ["Hey Skydive"])
        XCTAssertEqual(defaults.data(forKey: store.unreadableKey), future)
        XCTAssertEqual(defaults.data(forKey: store.key), future, "newer data is left for the newer build")
        XCTAssertEqual(store.load().map(\.phrase), ["Hey Skydive"])
        XCTAssertEqual(store.backups().count, 1, "loading again does not pile up copies")
    }

    func testCurrentVersionLoads() {
        let json = #"{"version":2,"triggers":[{"phrase":"Hey Notes","action":{"type":"pressShortcut","shortcut":{"keyCode":2,"modifierFlags":1048576}}}]}"#
        defaults.set(Data(json.utf8), forKey: store.key)
        XCTAssertEqual(store.load().map(\.action), [.pressShortcut(Hotkey(keyCode: 2, modifierFlags: Hotkey.command))])
        XCTAssertEqual(store.backups().count, 0)
    }

    func testVersion1Loads() {
        let json = #"{"version":1,"triggers":[{"phrase":"Hey Notes","shortcut":{"keyCode":2,"modifierFlags":1048576}}]}"#
        defaults.set(Data(json.utf8), forKey: store.key)
        XCTAssertEqual(store.load().map(\.phrase), ["Hey Notes"])
        XCTAssertEqual(store.backups().count, 0)
    }

    func testUnknownVersionsAreKeptNotMigrated() {
        let blobs = [
            #"{"version":0,"triggers":[{"phrase":"Hey Notes","shortcut":{"keyCode":2,"modifierFlags":1048576}}]}"#,
            #"{"version":-1,"triggers":[{"phrase":"Hey Notes","usesSkydiveShortcut":true}]}"#,
            #"{"triggers":[{"phrase":"Hey Notes","usesSkydiveShortcut":true}]}"#,
            #"{"version":null,"triggers":[{"phrase":"Hey Notes"}]}"#,
        ].map { Data($0.utf8) }
        for blob in blobs {
            let suite = "TriggerStoreSafetyTests-unknown-\(UUID().uuidString)"
            guard let defaults = UserDefaults(suiteName: suite) else { return XCTFail("no defaults suite") }
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = TriggerStore(defaults: defaults)
            defaults.set(blob, forKey: store.key)
            let text = String(decoding: blob, as: UTF8.self)
            let loaded = store.load()
            XCTAssertEqual(loaded.map(\.phrase), ["Hey Skydive"], "seed used, nothing migrated: \(text)")
            XCTAssertEqual(loaded.map(\.action), TriggerStore.defaultTriggers().map(\.action), text)
            XCTAssertEqual(store.load().map(\.phrase), ["Hey Skydive"], text)
            XCTAssertEqual(defaults.data(forKey: store.unreadableKey), blob, "backed up: \(text)")
            XCTAssertEqual(defaults.data(forKey: store.key), blob, "never overwritten: \(text)")
            XCTAssertEqual(store.backups().count, 1, "one copy: \(text)")
        }
    }

    func testAllEntriesMalformedFallsBackAndKeepsCopy() {
        let blob = Data(#"{"version":1,"triggers":[{"shortcut":{"keyCode":2}},42,"x"]}"#.utf8)
        defaults.set(blob, forKey: store.key)
        XCTAssertEqual(store.load().map(\.phrase), ["Hey Skydive"])
        XCTAssertEqual(defaults.data(forKey: store.unreadableKey), blob)
        XCTAssertEqual(store.load().map(\.phrase), ["Hey Skydive"], "seed was saved")
    }

    func testPartlyMalformedKeepsGoodEntriesAndACopy() {
        let blob = Data(#"{"version":1,"triggers":[{"phrase":"Hey Notes"},42]}"#.utf8)
        defaults.set(blob, forKey: store.key)
        XCTAssertEqual(store.load().map(\.phrase), ["Hey Notes"])
        XCTAssertEqual(defaults.data(forKey: store.unreadableKey), blob)
    }

    func testMissingVersionIsKeptAndSeedUsed() {
        let blob = Data(#"{"triggers":[{"phrase":"Hey Notes"}]}"#.utf8)
        defaults.set(blob, forKey: store.key)
        XCTAssertEqual(store.load().map(\.phrase), ["Hey Skydive"])
        XCTAssertEqual(defaults.data(forKey: store.unreadableKey), blob)
        XCTAssertEqual(defaults.data(forKey: store.key), blob, "left in place")
    }

    func testNonNumericVersionIsUnreadable() {
        let blob = Data(#"{"version":"2","triggers":[{"phrase":"Hey Notes"}]}"#.utf8)
        defaults.set(blob, forKey: store.key)
        XCTAssertEqual(store.load().map(\.phrase), ["Hey Skydive"])
        XCTAssertEqual(defaults.data(forKey: store.unreadableKey), blob)
    }

    func testEarlierBackupIsNeverOverwritten() {
        let first = Data("first junk".utf8)
        let second = Data(#"{"version":9,"triggers":[]}"#.utf8)
        defaults.set(first, forKey: store.key)
        _ = store.load()
        defaults.set(second, forKey: store.key)
        _ = store.load()
        XCTAssertEqual(defaults.data(forKey: store.unreadableKey), first)
        XCTAssertEqual(store.backups() as? [Data], [first, second])
    }

    func testBackupsAreCapped() {
        for index in 0..<(TriggerStore.maxBackups + 2) {
            defaults.set(Data("junk \(index)".utf8), forKey: store.key)
            _ = store.load()
        }
        let kept = store.backups() as? [Data]
        XCTAssertEqual(kept?.count, TriggerStore.maxBackups)
        XCTAssertEqual(kept?.first, Data("junk 0".utf8), "the oldest copies are the ones kept")
    }
}
