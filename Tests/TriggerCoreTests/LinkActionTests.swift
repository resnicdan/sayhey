import XCTest
@testable import TriggerCore

final class LinkTargetTests: XCTestCase {
    func testAcceptsCustomSchemesAndWebLinks() {
        for text in ["slack://channel?team=T123&id=C456", "https://meet.new", "notes://threads/new",
                     "shortcuts://run-shortcut?name=Morning", "mailto:someone@example.com", "HTTPS://Example.com/a"] {
            XCTAssertNotNil(LinkTarget.url(text), text)
        }
    }

    func testTrimsWhitespace() {
        XCTAssertEqual(LinkTarget.url("  https://meet.new \n")?.absoluteString, "https://meet.new")
        XCTAssertEqual(TriggerAction.openLink("\thttps://meet.new ").ready, .openLink(URL(string: "https://meet.new")!))
    }

    func testRejectsEmptyAndSchemeless() {
        for text: String? in [nil, "", "   \n", "meet.new", "www.example.com/path", "/Users/me/file.txt", ":nothing"] {
            XCTAssertNil(LinkTarget.url(text), String(describing: text))
        }
    }

    func testRejectsNothingAfterTheScheme() {
        for text in ["https:", "https://", "slack:///", "notes:"] {
            XCTAssertNil(LinkTarget.url(text), text)
        }
    }

    func testRejectsBlockedSchemes() {
        for text in ["file:///etc/hosts", "FILE:///etc/hosts", "javascript:alert(1)", "JavaScript:alert(1)",
                     "data:text/html,hi", " data:text/plain;base64,aGk="] {
            XCTAssertNil(LinkTarget.url(text), text)
        }
    }

    func testLabelIsHostForWebLinksElseScheme() {
        XCTAssertEqual(LinkTarget.label(URL(string: "https://meet.new")!), "meet.new")
        XCTAssertEqual(LinkTarget.label(URL(string: "http://example.com/a?b=c")!), "example.com")
        XCTAssertEqual(LinkTarget.label(URL(string: "slack://channel?team=T123&id=C456")!), "slack")
        XCTAssertEqual(LinkTarget.label(URL(string: "Shortcuts://run-shortcut?name=Morning")!), "shortcuts")
        XCTAssertEqual(LinkTarget.label(URL(string: "mailto:someone@example.com")!), "mailto")
    }
}

final class LinkActionTests: XCTestCase {
    let cmdD = Hotkey(keyCode: 2, modifierFlags: Hotkey.command)

    func testReadyOnlyForUsableLinks() {
        XCTAssertEqual(TriggerAction.openLink("notes://threads/new").ready, .openLink(URL(string: "notes://threads/new")!))
        for link: String? in [nil, "", "meet.new", "file:///tmp", "javascript:alert(1)", "data:,x"] {
            XCTAssertNil(TriggerAction.openLink(link).ready, String(describing: link))
        }
    }

    func testEncodedShape() throws {
        let data = try JSONEncoder().encode(TriggerAction.openLink("https://meet.new"))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["type", "link"])
        XCTAssertEqual(object["type"] as? String, "openLink")
        XCTAssertEqual(object["link"] as? String, "https://meet.new")
        let empty = try JSONSerialization.jsonObject(with: JSONEncoder().encode(TriggerAction.openLink(nil))) as? [String: Any]
        XCTAssertEqual(empty?.keys.sorted(), ["type"])
    }

    func testMalformedLinkValueResetsToEmptyLink() throws {
        let action = try JSONDecoder().decode(TriggerAction.self, from: Data(#"{"type":"openLink","link":42}"#.utf8))
        XCTAssertEqual(action, .openLink(nil))
    }

    // MARK: Validation

    func testUsableLinkHasNoIssues() {
        for link in ["https://meet.new", "slack://channel?team=T123&id=C456", "  shortcuts://run-shortcut?name=Morning  "] {
            let t = Trigger(phrase: "Hey Meeting", action: .openLink(link))
            XCTAssertNil(TriggerValidation.issues([t])[t.id], link)
            XCTAssertEqual(TriggerValidation.active([t]).map(\.id), [t.id], link)
        }
    }

    func testEmptyLinkIsMissing() {
        for link: String? in [nil, "", "  \n"] {
            let t = Trigger(phrase: "Hey Meeting", action: .openLink(link))
            XCTAssertEqual(TriggerValidation.issues([t])[t.id], [.missingLink], String(describing: link))
            XCTAssertEqual(TriggerValidation.active([t]), [])
        }
    }

    func testUnusableLinkIsInvalid() {
        for link in ["meet.new", "https://", "file:///etc/hosts", "javascript:alert(1)", "data:text/html,hi"] {
            let t = Trigger(phrase: "Hey Meeting", action: .openLink(link))
            XCTAssertEqual(TriggerValidation.issues([t])[t.id], [.invalidLink], link)
            XCTAssertEqual(TriggerValidation.active([t]), [], link)
            XCTAssertTrue(TriggerIssue.invalidLink.isError)
        }
    }

    func testIssueMessages() {
        XCTAssertEqual(TriggerIssue.invalidLink.message, "That doesn\u{2019}t look like a link SayHey can open.")
        XCTAssertEqual(TriggerIssue.missingLink.message, "Paste a link to open.")
    }

    func testUnusableLinkDoesNotClaimItsPhrase() {
        let broken = Trigger(phrase: "Hey Meeting", action: .openLink("meet.new"))
        let good = Trigger(phrase: "Hey Meeting", action: .openLink("https://meet.new"))
        XCTAssertNil(TriggerValidation.issues([broken, good])[good.id])
        XCTAssertEqual(TriggerValidation.active([broken, good]).map(\.id), [good.id])
    }

    // MARK: Firing

    func testFiresTheLink() {
        let t = Trigger(phrase: "Hey Meeting", action: .openLink(" https://meet.new "))
        XCTAssertEqual(Firing.target(for: t.id, in: [t])?.action, .openLink(URL(string: "https://meet.new")!))
    }

    func testNothingWhenLinkUnusable() {
        for link: String? in [nil, "", "meet.new", "file:///tmp", "javascript:alert(1)", "data:,x"] {
            let t = Trigger(phrase: "Hey Meeting", action: .openLink(link))
            XCTAssertNil(Firing.target(for: t.id, in: [t]), String(describing: link))
        }
    }

    func testLinkTriggersNeverNeedKeyAccess() {
        let link = Trigger(phrase: "Hey Meeting", action: .openLink("https://meet.new"))
        let slack = Trigger(phrase: "Hey Slack", action: .openLink("slack://channel?team=T123&id=C456"))
        let empty = Trigger(phrase: "Hey Empty", action: .openLink(nil))
        for triggers in [[link], [link, slack, empty], [link, .skydive()]] {
            XCTAssertFalse(Firing.needsKeyAccess(triggers), "\(triggers.map(\.phrase))")
            for requested in [false, true] {
                XCTAssertEqual(Firing.keyAccessRequest(triggers, alreadyRequested: requested), .none)
            }
        }
    }

    func testMixedListsStillFollowTheShortcutTrigger() {
        let link = Trigger(phrase: "Hey Meeting", action: .openLink("https://meet.new"))
        let press = Trigger(phrase: "Hey Mail", action: .pressShortcut(cmdD))
        XCTAssertTrue(Firing.needsKeyAccess([link, press]))
        XCTAssertEqual(Firing.keyAccessRequest([link, press], alreadyRequested: false), .prompt)
        XCTAssertEqual(Firing.keyAccessRequest([link, press], alreadyRequested: true), .openSettings)
        var off = press
        off.isEnabled = false
        XCTAssertFalse(Firing.needsKeyAccess([link, off]))
    }
}

final class LinkStorageTests: XCTestCase {
    var suiteName: String!
    var defaults: UserDefaults!
    var store: TriggerStore!

    override func setUp() {
        suiteName = "LinkStorageTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        store = TriggerStore(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testLinkTriggersRoundTrip() {
        let triggers = [
            Trigger.skydive(),
            Trigger(phrase: "Hey Meeting", action: .openLink("https://meet.new"), alternates: ["Hey Meetin"]),
            Trigger(phrase: "Hey Slack", action: .openLink("slack://channel?team=T123&id=C456"), isEnabled: false),
            Trigger(phrase: "Hey Blank", action: .openLink(nil)),
            Trigger(phrase: "Hey Broken", action: .openLink("meet.new")),
            Trigger(phrase: "Hey Notes", action: .pressShortcut(Hotkey(keyCode: 2, modifierFlags: Hotkey.command))),
        ]
        store.save(triggers)
        XCTAssertEqual(store.load(), triggers)
        XCTAssertEqual(TriggerStore(defaults: defaults).load(), triggers)
        XCTAssertEqual(store.backups().count, 0)
    }

    func testLinkTriggersSaveAsVersion2() throws {
        store.save([Trigger(phrase: "Hey Meeting", action: .openLink("https://meet.new"))])
        let data = try XCTUnwrap(defaults.data(forKey: store.key))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, 2)
    }

    func testStoredLinkLoads() {
        let json = #"""
        {"version":2,"triggers":[
          {"phrase":"Hey Meeting","action":{"type":"openLink","link":"https://meet.new"}},
          {"phrase":"Hey Blank","action":{"type":"openLink"}}
        ]}
        """#
        defaults.set(Data(json.utf8), forKey: store.key)
        XCTAssertEqual(store.load().map(\.action), [.openLink("https://meet.new"), .openLink(nil)])
        XCTAssertEqual(store.backups().count, 0)
    }

    func testExistingVersion2FileLoadsUnchanged() {
        let json = #"""
        {"version":2,"triggers":[
          {"id":"00000000-0000-0000-0000-000000000001","phrase":"Hey Skydive","alternates":["Hey Skydived"],"isEnabled":true,
           "action":{"type":"openApp","app":{"bundleID":"com.openai.sky.dive","name":"Skydive"}}},
          {"id":"00000000-0000-0000-0000-000000000002","phrase":"Hey Notes","alternates":[],"isEnabled":false,
           "action":{"type":"pressShortcut","shortcut":{"keyCode":2,"modifierFlags":1048576}}},
          {"id":"00000000-0000-0000-0000-000000000003","phrase":"Hey New","alternates":[],"isEnabled":true,
           "action":{"type":"openApp"}}
        ]}
        """#
        defaults.set(Data(json.utf8), forKey: store.key)
        XCTAssertEqual(store.load(), [
            Trigger(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, phrase: "Hey Skydive",
                    action: .openApp(.skydive), alternates: ["Hey Skydived"]),
            Trigger(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, phrase: "Hey Notes",
                    action: .pressShortcut(Hotkey(keyCode: 2, modifierFlags: Hotkey.command)), isEnabled: false),
            Trigger(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, phrase: "Hey New"),
        ])
        XCTAssertEqual(store.backups().count, 0)
    }

    func testExistingVersion1FileStillMigrates() {
        let json = #"""
        {"version":1,"triggers":[
          {"phrase":"Hey Skydive","usesSkydiveShortcut":true,"alternates":["Hey Skydived"]},
          {"phrase":"Hey Notes","shortcut":{"keyCode":2,"modifierFlags":1048576},"isEnabled":false}
        ]}
        """#
        defaults.set(Data(json.utf8), forKey: store.key)
        let triggers = store.load()
        XCTAssertEqual(triggers.map(\.phrase), ["Hey Skydive", "Hey Notes"])
        XCTAssertEqual(triggers.map(\.action), [.openApp(.skydive), .pressShortcut(Hotkey(keyCode: 2, modifierFlags: Hotkey.command))])
        XCTAssertEqual(triggers.map(\.isEnabled), [true, false])
        XCTAssertEqual(store.backups().count, 0)
    }

    /// Every link in EXAMPLES.md, with its placeholders filled in.
    func testDocumentedExamplesAreUsable() {
        let examples = [
            "https://meet.new",
            "zoommtg://zoom.us/join?confno=1234567890",
            "facetime://sam@example.com",
            "facetime-audio://+15551234567",
            "slack://channel?team=T123&id=C456",
            "slack://user?team=T123&id=U789",
            "sms:+15551234567",
            "mailto:sam@example.com?subject=Quick%20question",
            "https://docs.new",
            "https://sheets.new",
            "https://slides.new",
            "https://cal.new",
            "https://linear.new",
            "https://claude.ai/new",
            "codex://threads/new",
            "codex://dots",
            "notion://www.notion.so/Roadmap-0123456789abcdef",
            "figma://file/AbCdEf123456",
            "cursor://file/Users/me/project",
            "spotify:playlist:37i9dQZF1DX8NTLI2TtZa6",
            "maps://?daddr=1+Main+Street+Springfield",
            "x-apple.systempreferences:com.apple.Sound-Settings.extension",
            "x-apple.systempreferences:com.apple.BluetoothSettings",
            "shortcuts://run-shortcut?name=Good%20Morning",
        ]
        for text in examples {
            XCTAssertNotNil(LinkTarget.url(text), text)
        }
    }
}
