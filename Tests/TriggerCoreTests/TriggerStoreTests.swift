import XCTest
@testable import TriggerCore

final class TriggerStoreTests: XCTestCase {
    var suiteName: String!
    var defaults: UserDefaults!
    var store: TriggerStore!

    override func setUp() {
        suiteName = "TriggerStoreTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        store = TriggerStore(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testSeedsSkydiveOnFirstLaunch() {
        let triggers = store.load()
        XCTAssertEqual(triggers.count, 1)
        let seeded = triggers[0]
        XCTAssertEqual(seeded.phrase, "Hey Skydive")
        XCTAssertEqual(seeded.action, .openApp(AppTarget(bundleID: "com.openai.sky.dive", name: "Skydive")))
        XCTAssertTrue(seeded.isEnabled)
        XCTAssertEqual(seeded.alternates, ["Hey Skydived"])
        XCTAssertNotNil(defaults.data(forKey: store.key), "seed is saved")
    }

    func testSeedIsStableAcrossLoads() {
        let first = store.load()
        XCTAssertEqual(store.load(), first)
    }

    func testRoundTrip() {
        let triggers = [
            Trigger.skydive(),
            Trigger(phrase: "Hey Notes", action: .pressShortcut(Hotkey(keyCode: 45, modifierFlags: Hotkey.command | Hotkey.shift)),
                    isEnabled: false, alternates: ["Hey Knots"]),
            Trigger(phrase: "Hey Mail", action: .openApp(AppTarget(bundleID: "com.example.mail", name: "Mail"))),
            Trigger(phrase: "Hey New"),
            Trigger(phrase: "Hey Unrecorded", action: .pressShortcut(nil)),
        ]
        store.save(triggers)
        XCTAssertEqual(store.load(), triggers)
        XCTAssertEqual(TriggerStore(defaults: defaults).load(), triggers)
    }

    func testEmptyListIsRespected() {
        store.save([])
        XCTAssertEqual(store.load(), [])
    }

    func testStoredFormat() throws {
        let trigger = Trigger(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                              phrase: "Hey Notes", action: .pressShortcut(Hotkey(keyCode: 2, modifierFlags: Hotkey.command)))
        store.save([trigger, .skydive()])
        let data = try XCTUnwrap(defaults.data(forKey: store.key))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, 2)
        let triggers = try XCTUnwrap(object["triggers"] as? [[String: Any]])
        XCTAssertEqual(triggers[0]["phrase"] as? String, "Hey Notes")
        let press = try XCTUnwrap(triggers[0]["action"] as? [String: Any])
        XCTAssertEqual(press["type"] as? String, "pressShortcut")
        XCTAssertEqual((press["shortcut"] as? [String: Any])?["keyCode"] as? Int, 2)
        let open = try XCTUnwrap(triggers[1]["action"] as? [String: Any])
        XCTAssertEqual(open["type"] as? String, "openApp")
        XCTAssertEqual((open["app"] as? [String: Any])?["bundleID"] as? String, "com.openai.sky.dive")
        XCTAssertEqual((open["app"] as? [String: Any])?["name"] as? String, "Skydive")
    }

    func testCorruptedDataFallsBackToSeedAndKeepsCopy() {
        let junk = Data("not json".utf8)
        defaults.set(junk, forKey: store.key)
        let triggers = store.load()
        XCTAssertEqual(triggers.map(\.phrase), ["Hey Skydive"])
        XCTAssertEqual(defaults.data(forKey: store.unreadableKey), junk)
        XCTAssertEqual(store.load().map(\.phrase), ["Hey Skydive"])
    }

    func testWrongTypeFallsBackToSeed() {
        defaults.set("a string", forKey: store.key)
        XCTAssertEqual(store.load().map(\.phrase), ["Hey Skydive"])
        XCTAssertEqual(defaults.string(forKey: store.unreadableKey), "a string")
    }

    func testWrongShapeFallsBackToSeed() {
        defaults.set(Data(#"[{"phrase":"Hey Notes"}]"#.utf8), forKey: store.key)
        XCTAssertEqual(store.load().map(\.phrase), ["Hey Skydive"])
    }

    func testMalformedEntryIsDroppedOthersKept() {
        let json = #"""
        {"version":1,"triggers":[
          {"phrase":"Hey Notes","shortcut":{"keyCode":2,"modifierFlags":1048576}},
          {"shortcut":{"keyCode":2}},
          42
        ]}
        """#
        defaults.set(Data(json.utf8), forKey: store.key)
        let triggers = store.load()
        XCTAssertEqual(triggers.map(\.phrase), ["Hey Notes"])
    }

    func testMissingFieldsGetDefaults() throws {
        let json = #"{"version":1,"triggers":[{"phrase":"Hey Notes","shortcut":{"keyCode":"bad"}}]}"#
        defaults.set(Data(json.utf8), forKey: store.key)
        let trigger = try XCTUnwrap(store.load().first)
        XCTAssertEqual(trigger.phrase, "Hey Notes")
        XCTAssertEqual(trigger.action, .pressShortcut(nil))
        XCTAssertTrue(trigger.isEnabled)
        XCTAssertEqual(trigger.alternates, [])
    }

    func testMissingOrMalformedActionGetsDefaults() throws {
        let json = #"""
        {"version":2,"triggers":[
          {"phrase":"Hey One"},
          {"phrase":"Hey Two","action":{"type":"pressShortcut","shortcut":{"keyCode":"bad"}}},
          {"phrase":"Hey Three","action":{"type":"openApp","app":{"name":"No ID"}}},
          {"phrase":"Hey Four","action":{"type":"openApp","app":{"bundleID":"com.example.four"}}},
          {"phrase":"Hey Five","action":42}
        ]}
        """#
        defaults.set(Data(json.utf8), forKey: store.key)
        let triggers = store.load()
        XCTAssertEqual(triggers.map(\.action), [
            .openApp(nil),
            .pressShortcut(nil),
            .openApp(nil),
            .openApp(AppTarget(bundleID: "com.example.four", name: "com.example.four")),
            .openApp(nil),
        ])
        XCTAssertEqual(store.backups().count, 0, "every entry was readable")
    }

    func testUnknownActionTypeResetsOnlyThatAction() {
        let blob = Data(#"""
        {"version":2,"triggers":[
          {"phrase":"Hey Notes","action":{"type":"runScript"}},
          {"phrase":"Hey Mail","action":{"type":"openApp","app":{"bundleID":"com.example.mail","name":"Mail"}}}
        ]}
        """#.utf8)
        defaults.set(blob, forKey: store.key)
        let triggers = store.load()
        XCTAssertEqual(triggers.map(\.phrase), ["Hey Notes", "Hey Mail"])
        XCTAssertEqual(triggers.first?.action, .openApp(nil), "an unreadable action is reset, the phrase is kept")
    }

    func testDuplicateIDsCollapse() {
        let a = Trigger(phrase: "Hey Notes")
        var b = Trigger(phrase: "Hey Other")
        b.id = a.id
        store.save([a, b])
        XCTAssertEqual(store.load().map(\.phrase), ["Hey Notes"])
    }

    func testStoredModifierBitsAreMasked() throws {
        let json = #"{"version":1,"triggers":[{"phrase":"Hey Notes","shortcut":{"keyCode":2,"modifierFlags":1048832}}]}"#
        defaults.set(Data(json.utf8), forKey: store.key)
        XCTAssertEqual(try XCTUnwrap(store.load().first).action,
                       .pressShortcut(Hotkey(keyCode: 2, modifierFlags: Hotkey.command)))
    }
}

final class MigrationTests: XCTestCase {
    var suiteName: String!
    var defaults: UserDefaults!
    var store: TriggerStore!

    override func setUp() {
        suiteName = "MigrationTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        store = TriggerStore(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func loadV1(_ json: String) -> [Trigger] {
        defaults.set(Data(json.utf8), forKey: store.key)
        return store.load()
    }

    func testTriggerThatFollowedSkydiveOpensSkydive() throws {
        let triggers = loadV1(#"""
        {"version":1,"triggers":[{"id":"00000000-0000-0000-0000-00000000000A","phrase":"Hey Skydive",
          "usesSkydiveShortcut":true,"isEnabled":true,"alternates":["Hey Skydived"]}]}
        """#)
        let trigger = try XCTUnwrap(triggers.first)
        XCTAssertEqual(trigger.id, UUID(uuidString: "00000000-0000-0000-0000-00000000000A"))
        XCTAssertEqual(trigger.phrase, "Hey Skydive")
        XCTAssertEqual(trigger.action, .openApp(.skydive))
        XCTAssertEqual(trigger.alternates, ["Hey Skydived"])
        XCTAssertTrue(trigger.isEnabled)
    }

    func testFollowingSkydiveWinsOverAStaleShortcut() {
        let triggers = loadV1(#"""
        {"version":1,"triggers":[{"phrase":"Hey Skydive","usesSkydiveShortcut":true,
          "shortcut":{"keyCode":2,"modifierFlags":1048576}}]}
        """#)
        XCTAssertEqual(triggers.map(\.action), [.openApp(.skydive)])
    }

    func testExplicitShortcutStaysAShortcut() throws {
        let triggers = loadV1(#"""
        {"version":1,"triggers":[{"phrase":"Hey Notes","usesSkydiveShortcut":false,"isEnabled":false,
          "shortcut":{"keyCode":45,"modifierFlags":1179648},"alternates":["Hey Knots"]}]}
        """#)
        let trigger = try XCTUnwrap(triggers.first)
        XCTAssertEqual(trigger.action, .pressShortcut(Hotkey(keyCode: 45, modifierFlags: Hotkey.command | Hotkey.shift)))
        XCTAssertFalse(trigger.isEnabled)
        XCTAssertEqual(trigger.alternates, ["Hey Knots"])
    }

    func testMixedListKeepsOrderAndKinds() {
        let triggers = loadV1(#"""
        {"version":1,"triggers":[
          {"phrase":"Hey Notes","shortcut":{"keyCode":2,"modifierFlags":1048576}},
          {"phrase":"Hey Skydive","usesSkydiveShortcut":true},
          {"phrase":"Hey Empty"}
        ]}
        """#)
        XCTAssertEqual(triggers.map(\.phrase), ["Hey Notes", "Hey Skydive", "Hey Empty"])
        XCTAssertEqual(triggers.map(\.action), [
            .pressShortcut(Hotkey(keyCode: 2, modifierFlags: Hotkey.command)),
            .openApp(.skydive),
            .pressShortcut(nil),
        ])
        XCTAssertEqual(store.backups().count, 0, "migration is not a failure")
    }

    func testMigratedListSavesAsVersion2AndReloads() throws {
        let migrated = loadV1(#"{"version":1,"triggers":[{"phrase":"Hey Skydive","usesSkydiveShortcut":true}]}"#)
        store.save(migrated)
        let data = try XCTUnwrap(defaults.data(forKey: store.key))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, 2)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("usesSkydiveShortcut"))
        XCTAssertEqual(store.load(), migrated)
    }

    func testV1SeedMigratesToTheV2Seed() {
        let triggers = loadV1(#"{"version":1,"triggers":[{"phrase":"Hey Skydive","usesSkydiveShortcut":true,"alternates":["Hey Skydived"]}]}"#)
        XCTAssertEqual(triggers.map(\.action), TriggerStore.defaultTriggers().map(\.action))
        XCTAssertEqual(TriggerValidation.issues(triggers), [:])
    }
}

final class TriggerActionCodingTests: XCTestCase {
    private func roundTrip(_ action: TriggerAction) throws -> TriggerAction {
        try JSONDecoder().decode(TriggerAction.self, from: JSONEncoder().encode(action))
    }

    func testRoundTripsEveryShape() throws {
        let cases: [TriggerAction] = [
            .openApp(.skydive),
            .openApp(nil),
            .pressShortcut(Hotkey(keyCode: 96, modifierFlags: 0)),
            .pressShortcut(nil),
            .openLink("slack://channel?team=T123&id=C456"),
            .openLink(nil),
        ]
        for action in cases {
            XCTAssertEqual(try roundTrip(action), action, "\(action)")
        }
    }

    func testEncodedShape() throws {
        let data = try JSONEncoder().encode(TriggerAction.openApp(.skydive))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["type", "app"])
        XCTAssertEqual(object["type"] as? String, "openApp")
        let empty = try JSONSerialization.jsonObject(with: JSONEncoder().encode(TriggerAction.pressShortcut(nil))) as? [String: Any]
        XCTAssertEqual(empty?.keys.sorted(), ["type"])
    }

    func testUnknownTypeFails() {
        XCTAssertThrowsError(try JSONDecoder().decode(TriggerAction.self, from: Data(#"{"type":"runScript"}"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(TriggerAction.self, from: Data(#"{"app":{"bundleID":"x"}}"#.utf8)))
    }

    func testKinds() {
        XCTAssertEqual(TriggerAction.openApp(nil).kind, .openApp)
        XCTAssertEqual(TriggerAction.pressShortcut(nil).kind, .pressShortcut)
        XCTAssertEqual(TriggerAction.openLink(nil).kind, .openLink)
    }

    func testReadyOnlyWhenComplete() {
        XCTAssertEqual(TriggerAction.openApp(.skydive).ready, .openApp(.skydive))
        XCTAssertNil(TriggerAction.openApp(nil).ready)
        XCTAssertNil(TriggerAction.openApp(AppTarget(bundleID: " \n", name: "Blank")).ready)
        let f5 = Hotkey(keyCode: 96, modifierFlags: 0)
        XCTAssertEqual(TriggerAction.pressShortcut(f5).ready, .pressShortcut(f5))
        XCTAssertNil(TriggerAction.pressShortcut(nil).ready)
        XCTAssertNil(TriggerAction.pressShortcut(Hotkey(keyCode: 0, modifierFlags: 0)).ready)
    }
}

/// Guards the privacy claims that depend on files outside the core module's API.
final class PrivacySurfaceTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func swiftFiles(in folder: String) throws -> [URL] {
        let dir = root.appendingPathComponent(folder)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        return names.filter { $0.hasSuffix(".swift") }.map { dir.appendingPathComponent($0) }
    }

    func testNoSourceReadsAnotherAppsPreferences() throws {
        // Split so this file does not match the repository-wide scan for the same words.
        let forbidden = ["CFPreferences", "Tiny" + "sky", "launcher" + "Shortcut", "Skydive" + "Settings",
                         "shared-" + "preference", "persistentDomain(forName"]
        let files = try swiftFiles(in: "Sources/TriggerCore") + swiftFiles(in: "Sources/TriggerApp")
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for word in forbidden {
                XCTAssertFalse(text.contains(word), "\(file.lastPathComponent) mentions \(word)")
            }
        }
    }

    func testEntitlementsAreExactlySandboxAndMicrophone() throws {
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/App.entitlements"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(Set(plist.keys), ["com.apple.security.app-sandbox", "com.apple.security.device.audio-input"])
        XCTAssertEqual(plist["com.apple.security.app-sandbox"] as? Bool, true)
        XCTAssertEqual(plist["com.apple.security.device.audio-input"] as? Bool, true)
    }
}

final class TriggerTests: XCTestCase {
    func testSeedOpensSkydiveApp() {
        let trigger = Trigger.skydive()
        XCTAssertEqual(trigger.phrase, "Hey Skydive")
        XCTAssertEqual(trigger.alternates, ["Hey Skydived"])
        XCTAssertEqual(trigger.action, .openApp(AppTarget(bundleID: "com.openai.sky.dive", name: "Skydive")))
        XCTAssertEqual(AppTarget.skydive.bundleID, "com.openai.sky.dive")
    }

    func testNewTriggersDefaultToOpenApp() {
        XCTAssertEqual(Trigger(phrase: "Hey Notes").action, .openApp(nil))
    }

    func testAppTargetCompleteness() {
        XCTAssertTrue(AppTarget.skydive.isComplete)
        XCTAssertFalse(AppTarget(bundleID: "", name: "Empty").isComplete)
        XCTAssertFalse(AppTarget(bundleID: "  ", name: "Spaces").isComplete)
    }
}

final class TriggerValidationTests: XCTestCase {
    let cmdD = Hotkey(keyCode: 2, modifierFlags: Hotkey.command)

    func testSeededTriggerIsValid() {
        let triggers = TriggerStore.defaultTriggers()
        XCTAssertEqual(TriggerValidation.issues(triggers), [:])
        XCTAssertEqual(TriggerValidation.active(triggers), triggers)
    }

    func testEmptyPhrase() {
        for phrase in ["", "   ", "?!"] {
            let t = Trigger(phrase: phrase, action: .pressShortcut(cmdD))
            XCTAssertEqual(TriggerValidation.issues([t])[t.id], [.emptyPhrase], phrase)
            XCTAssertEqual(TriggerValidation.active([t]), [])
        }
    }

    func testDuplicatesFlagTheLaterOne() {
        let a = Trigger(phrase: "Hey Notes", action: .pressShortcut(cmdD))
        let b = Trigger(phrase: "hi  no-tes", action: .pressShortcut(cmdD))
        let issues = TriggerValidation.issues([a, b])
        XCTAssertNil(issues[a.id])
        XCTAssertEqual(issues[b.id], [.duplicatePhrase("Hey Notes")])
        XCTAssertEqual(TriggerValidation.active([a, b]).map(\.id), [a.id])
    }

    func testAlternateCollidingWithAnotherPhraseIsDuplicate() {
        let a = Trigger(phrase: "Hey Notes", action: .pressShortcut(cmdD))
        let b = Trigger(phrase: "Hey Nova", action: .pressShortcut(cmdD), alternates: ["Hey Notes"])
        XCTAssertEqual(TriggerValidation.issues([a, b])[b.id], [.duplicatePhrase("Hey Notes")])
    }

    func testDisabledTriggersDoNotClaimPhrases() {
        let a = Trigger(phrase: "Hey Notes", action: .pressShortcut(cmdD), isEnabled: false)
        let b = Trigger(phrase: "Hey Notes", action: .pressShortcut(cmdD))
        let issues = TriggerValidation.issues([a, b])
        XCTAssertNil(issues[a.id])
        XCTAssertNil(issues[b.id])
        XCTAssertEqual(TriggerValidation.active([a, b]).map(\.id), [b.id])
    }

    func testShortPhraseIsWarningOnly() {
        for phrase in ["Computer", "Hi Zed", "Zed"] {
            let t = Trigger(phrase: phrase, action: .pressShortcut(cmdD))
            XCTAssertEqual(TriggerValidation.issues([t])[t.id], [.shortPhrase(phrase)], phrase)
            XCTAssertEqual(TriggerValidation.active([t]).count, 1, phrase)
        }
        XCTAssertFalse(TriggerIssue.shortPhrase("Zed").isError)
    }

    func testMissingShortcut() {
        let t = Trigger(phrase: "Hey Notes", action: .pressShortcut(nil))
        XCTAssertEqual(TriggerValidation.issues([t])[t.id], [.missingShortcut])
        XCTAssertEqual(TriggerValidation.active([t]), [])
    }

    func testMissingApp() {
        for action: TriggerAction in [.openApp(nil), .openApp(AppTarget(bundleID: "", name: "Empty")),
                                      .openApp(AppTarget(bundleID: " \t", name: "Spaces"))] {
            let t = Trigger(phrase: "Hey Notes", action: action)
            XCTAssertEqual(TriggerValidation.issues([t])[t.id], [.missingApp], "\(action)")
            XCTAssertEqual(TriggerValidation.active([t]), [], "\(action)")
        }
        XCTAssertEqual(TriggerValidation.issues([Trigger(phrase: "Hey Notes")]).values.first, [.missingApp],
                       "a new trigger asks for an app")
    }

    func testCompleteOpenAppIsValid() {
        let t = Trigger(phrase: "Hey Notes", action: .openApp(AppTarget(bundleID: "com.example.notes", name: "Notes")))
        XCTAssertNil(TriggerValidation.issues([t])[t.id])
        XCTAssertEqual(TriggerValidation.active([t]).map(\.id), [t.id])
    }

    func testIncompleteActionDoesNotClaimItsPhrase() {
        let incomplete = Trigger(phrase: "Hey Notes")
        let complete = Trigger(phrase: "Hey Notes", action: .openApp(AppTarget(bundleID: "com.example.notes", name: "Notes")))
        XCTAssertNil(TriggerValidation.issues([incomplete, complete])[complete.id])
        XCTAssertEqual(TriggerValidation.active([incomplete, complete]).map(\.id), [complete.id])
    }

    func testMissingActionAddsToPhraseIssues() {
        let t = Trigger(phrase: "Hey", action: .pressShortcut(nil))
        XCTAssertEqual(TriggerValidation.issues([t])[t.id], [.greetingOnly("Hey"), .missingShortcut])
    }

    func testInvalidShortcut() {
        let t = Trigger(phrase: "Hey Notes", action: .pressShortcut(Hotkey(keyCode: 0, modifierFlags: 0)))
        XCTAssertEqual(TriggerValidation.issues([t])[t.id], [.invalidShortcut])
        let f5 = Trigger(phrase: "Hey Notes", action: .pressShortcut(Hotkey(keyCode: 96, modifierFlags: 0)))
        XCTAssertNil(TriggerValidation.issues([f5])[f5.id])
    }

    func testDisabledIsNotActive() {
        let t = Trigger(phrase: "Hey Notes", action: .pressShortcut(cmdD), isEnabled: false)
        XCTAssertEqual(TriggerValidation.active([t]), [])
    }

    func testAllIssuesHaveMessages() {
        let all: [TriggerIssue] = [.emptyPhrase, .greetingOnly("Hey"), .tooShort("Yo"), .duplicatePhrase("Hey Notes"),
                                   .overlapsPhrase("Hey Sky"), .missingApp, .missingShortcut, .invalidShortcut,
                                   .missingLink, .invalidLink, .shortPhrase("Zed")]
        for issue in all {
            XCTAssertFalse(issue.message.isEmpty)
        }
    }

    func testParseAlternates() {
        XCTAssertEqual(TriggerValidation.parseAlternates("Hey Knots, hi notes,,  , !!\nHey Nodes"),
                       ["Hey Knots", "hi notes", "Hey Nodes"])
        XCTAssertEqual(TriggerValidation.parseAlternates(""), [])
    }
}
