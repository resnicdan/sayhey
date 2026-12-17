import XCTest
@testable import TriggerCore

final class FiringTests: XCTestCase {
    let cmdD = Hotkey(keyCode: 2, modifierFlags: Hotkey.command)
    let optSpace = Hotkey(keyCode: 49, modifierFlags: Hotkey.option)
    let notesApp = AppTarget(bundleID: "com.example.notes", name: "Notes")

    func testFiresTheMatchedTriggerById() {
        let notes = Trigger(phrase: "Hey Notes", action: .pressShortcut(cmdD))
        let mail = Trigger(phrase: "Hey Mail", action: .pressShortcut(Hotkey(keyCode: 46, modifierFlags: Hotkey.command)))
        let target = Firing.target(for: mail.id, in: [notes, mail])
        XCTAssertEqual(target?.trigger.id, mail.id)
        XCTAssertEqual(target?.action, .pressShortcut(Hotkey(keyCode: 46, modifierFlags: Hotkey.command)))
    }

    func testReturnsOpenAppAction() {
        let notes = Trigger(phrase: "Hey Notes", action: .openApp(notesApp))
        let mail = Trigger(phrase: "Hey Mail", action: .pressShortcut(cmdD))
        XCTAssertEqual(Firing.target(for: notes.id, in: [notes, mail])?.action, .openApp(notesApp))
        XCTAssertEqual(Firing.target(for: mail.id, in: [notes, mail])?.action, .pressShortcut(cmdD))
    }

    func testSeededTriggerOpensSkydive() {
        let skydive = Trigger.skydive()
        XCTAssertEqual(Firing.target(for: skydive.id, in: [skydive])?.action,
                       .openApp(AppTarget(bundleID: "com.openai.sky.dive", name: "Skydive")))
    }

    func testUsesTheCurrentActionNotTheMatchedSnapshot() {
        var notes = Trigger(phrase: "Hey Notes", action: .pressShortcut(cmdD))
        let id = notes.id
        notes.action = .pressShortcut(optSpace)
        XCTAssertEqual(Firing.target(for: id, in: [notes])?.action, .pressShortcut(optSpace))
        notes.action = .openApp(notesApp)
        XCTAssertEqual(Firing.target(for: id, in: [notes])?.action, .openApp(notesApp))
    }

    func testNothingWhenTriggerRemovedOrDisabled() {
        let notes = Trigger(phrase: "Hey Notes", action: .pressShortcut(cmdD))
        XCTAssertNil(Firing.target(for: notes.id, in: []))
        var off = notes
        off.isEnabled = false
        XCTAssertNil(Firing.target(for: notes.id, in: [off]))
    }

    func testNothingWhenTriggerNowHasAnError() {
        let first = Trigger(phrase: "Hey Notes", action: .pressShortcut(cmdD))
        let duplicate = Trigger(phrase: "hi notes", action: .pressShortcut(cmdD))
        XCTAssertNil(Firing.target(for: duplicate.id, in: [first, duplicate]))
        let invalid = Trigger(phrase: "Hey Notes", action: .pressShortcut(Hotkey(keyCode: 0, modifierFlags: 0)))
        XCTAssertNil(Firing.target(for: invalid.id, in: [invalid]))
    }

    func testNothingWhenActionIncomplete() {
        for action: TriggerAction in [.openApp(nil), .openApp(AppTarget(bundleID: "  ", name: "Blank")), .pressShortcut(nil)] {
            let trigger = Trigger(phrase: "Hey Notes", action: action)
            XCTAssertNil(Firing.target(for: trigger.id, in: [trigger]), "\(action)")
        }
    }

    func testKeyAccessNeededOnlyForEnabledShortcutTriggers() {
        let open = Trigger(phrase: "Hey Notes", action: .openApp(notesApp))
        XCTAssertFalse(Firing.needsKeyAccess([]))
        XCTAssertFalse(Firing.needsKeyAccess([open, .skydive()]))
        XCTAssertFalse(Firing.needsKeyAccess(TriggerStore.defaultTriggers()), "out of the box, no key access")
        let press = Trigger(phrase: "Hey Mail", action: .pressShortcut(cmdD))
        XCTAssertTrue(Firing.needsKeyAccess([open, press]))
        var off = press
        off.isEnabled = false
        XCTAssertFalse(Firing.needsKeyAccess([open, off]), "a disabled shortcut trigger needs nothing")
        let unrecorded = Trigger(phrase: "Hey Mail", action: .pressShortcut(nil))
        XCTAssertFalse(Firing.needsKeyAccess([unrecorded]), "nothing to press until a shortcut is recorded")
        let invalid = Trigger(phrase: "Hey Mail", action: .pressShortcut(Hotkey(keyCode: 0, modifierFlags: 0)))
        XCTAssertFalse(Firing.needsKeyAccess([invalid]), "an unusable shortcut needs nothing")
        XCTAssertTrue(Firing.needsKeyAccess([unrecorded, invalid, press]))
        let f5 = Trigger(phrase: "Hey Mail", action: .pressShortcut(Hotkey(keyCode: 96, modifierFlags: 0)))
        XCTAssertTrue(Firing.needsKeyAccess([f5]), "a function key on its own is usable")
    }

    func testKeyAccessRequestNeverAsksWithoutAUsableShortcutTrigger() {
        let open = Trigger(phrase: "Hey Notes", action: .openApp(notesApp))
        let unrecorded = Trigger(phrase: "Hey Mail", action: .pressShortcut(nil))
        var off = Trigger(phrase: "Hey Mail", action: .pressShortcut(cmdD))
        off.isEnabled = false
        for triggers in [[], [open], TriggerStore.defaultTriggers(), [unrecorded], [off]] {
            for requested in [false, true] {
                XCTAssertEqual(Firing.keyAccessRequest(triggers, alreadyRequested: requested), .none,
                               "\(triggers.map(\.phrase)) requested: \(requested)")
            }
        }
    }

    func testKeyAccessRequestPromptsOnceThenOpensSettings() {
        let press = Trigger(phrase: "Hey Mail", action: .pressShortcut(cmdD))
        XCTAssertEqual(Firing.keyAccessRequest([press], alreadyRequested: false), .prompt)
        XCTAssertEqual(Firing.keyAccessRequest([press], alreadyRequested: true), .openSettings)
    }
}

final class AppLocationTests: XCTestCase {
    let running = URL(fileURLWithPath: "/Applications/Running.app")
    let installed = URL(fileURLWithPath: "/Applications/Installed.app")

    func testPrefersTheRunningInstance() {
        let url = AppLocation.url(
            for: "com.example.notes",
            running: [(bundleID: "com.example.notes", url: running)],
            installed: { XCTFail("not consulted when running"); return self.installed })
        XCTAssertEqual(url, running)
    }

    func testIgnoresOtherBundleIDs() {
        let url = AppLocation.url(
            for: "com.example.notes",
            running: [(bundleID: "com.example.other", url: running), (bundleID: nil, url: running),
                      (bundleID: "com.example.NOTES", url: running)],
            installed: { self.installed })
        XCTAssertEqual(url, installed)
    }

    func testSkipsARunningInstanceWithoutAURL() {
        let url = AppLocation.url(
            for: "com.example.notes",
            running: [(bundleID: "com.example.notes", url: nil), (bundleID: "com.example.notes", url: running)],
            installed: { self.installed })
        XCTAssertEqual(url, running)
    }

    func testFallsBackToInstalledOrNothing() {
        XCTAssertEqual(AppLocation.url(for: "com.example.notes", running: [], installed: { self.installed }), installed)
        XCTAssertNil(AppLocation.url(for: "com.example.notes", running: [], installed: { nil }))
    }
}

final class AppChoicesTests: XCTestCase {
    let notes = AppTarget(bundleID: "com.example.notes", name: "Notes")
    let mail = AppTarget(bundleID: "com.example.mail", name: "mail")
    let zed = AppTarget(bundleID: "com.example.zed", name: "Zed")

    func testSortedByNameAndDeduplicated() {
        let list = AppChoices.list(running: [zed, notes, mail, notes], chosen: nil, ownBundleID: nil)
        XCTAssertEqual(list, [mail, notes, zed])
    }

    func testIncludesChosenAppEvenWhenNotRunning() {
        let list = AppChoices.list(running: [zed, notes], chosen: .skydive, ownBundleID: nil)
        XCTAssertEqual(list, [notes, .skydive, zed])
        XCTAssertEqual(AppChoices.list(running: [notes], chosen: notes, ownBundleID: nil), [notes])
    }

    func testLeavesOutItselfAndBlankEntries() {
        let own = AppTarget(bundleID: "io.example.sayhey", name: "SayHey")
        let blank = AppTarget(bundleID: "", name: "Blank")
        let list = AppChoices.list(running: [own, notes, blank], chosen: blank, ownBundleID: own.bundleID)
        XCTAssertEqual(list, [notes])
    }
}

final class OnDeviceSpeechTests: XCTestCase {
    func testReadyOnlyWhenAvailableAndOnDevice() {
        XCTAssertNil(OnDeviceSpeech.problem(hasRecognizer: true, isAvailable: true, supportsOnDevice: true))
    }

    func testBlocksOtherwise() {
        XCTAssertNotNil(OnDeviceSpeech.problem(hasRecognizer: false, isAvailable: true, supportsOnDevice: true))
        XCTAssertNotNil(OnDeviceSpeech.problem(hasRecognizer: true, isAvailable: false, supportsOnDevice: true))
        XCTAssertNotNil(OnDeviceSpeech.problem(hasRecognizer: true, isAvailable: true, supportsOnDevice: false))
        XCTAssertNotNil(OnDeviceSpeech.problem(hasRecognizer: true, isAvailable: false, supportsOnDevice: false))
    }
}

final class LastHeardTests: XCTestCase {
    let t0 = Date(timeIntervalSinceReferenceDate: 1000)

    func testKeepsOnlyTheTail() {
        let long = String(repeating: "a", count: 100) + " hey skydive"
        let tail = LastHeardState.tail(long)
        XCTAssertEqual(tail.count, LastHeardState.maxCharacters)
        XCTAssertTrue(tail.hasPrefix("\u{2026}"))
        XCTAssertTrue(tail.hasSuffix("hey skydive"))
        XCTAssertEqual(LastHeardState.tail("  hey skydive "), "hey skydive")
        XCTAssertEqual(LastHeardState.tail(String(repeating: "b", count: 60)).count, 60)
    }

    func testIgnoresBlank() {
        var state = LastHeardState()
        XCTAssertEqual(state.receive("   ", at: t0), .ignored)
        XCTAssertNil(state.snippet)
    }

    func testThrottlesAndKeepsTheLatest() {
        var state = LastHeardState()
        XCTAssertEqual(state.receive("hey", at: t0), .published)
        let soon = t0.addingTimeInterval(0.1)
        XCTAssertEqual(state.receive("hey sky", at: soon),
                       .deferred(until: t0.addingTimeInterval(LastHeardState.minimumInterval)))
        _ = state.receive("hey skydive", at: t0.addingTimeInterval(0.2))
        XCTAssertEqual(state.snippet?.text, "hey", "held back until the throttle allows")
        XCTAssertTrue(state.flush(at: t0.addingTimeInterval(0.25)))
        XCTAssertEqual(state.snippet?.text, "hey skydive")
        XCTAssertFalse(state.flush(at: t0.addingTimeInterval(0.3)), "nothing pending")
        XCTAssertEqual(state.receive("hey skydive open", at: t0.addingTimeInterval(1)), .published)
    }

    func testExpiresAfterLifetime() {
        var state = LastHeardState()
        _ = state.receive("hey skydive", at: t0)
        XCTAssertEqual(state.expiry, t0.addingTimeInterval(LastHeardState.lifetime))
        XCTAssertFalse(state.expire(at: t0.addingTimeInterval(LastHeardState.lifetime - 1)))
        XCTAssertNotNil(state.snippet)
        XCTAssertTrue(state.expire(at: t0.addingTimeInterval(LastHeardState.lifetime)))
        XCTAssertNil(state.snippet)
        XCTAssertNil(state.expiry)
    }

    func testExpiryMovesWithEachUpdate() {
        var state = LastHeardState()
        _ = state.receive("hey", at: t0)
        _ = state.receive("hey sky", at: t0.addingTimeInterval(20))
        XCTAssertFalse(state.expire(at: t0.addingTimeInterval(LastHeardState.lifetime)))
        XCTAssertTrue(state.expire(at: t0.addingTimeInterval(20 + LastHeardState.lifetime)))
    }

    func testClear() {
        var state = LastHeardState()
        _ = state.receive("hey", at: t0)
        _ = state.receive("hey sky", at: t0.addingTimeInterval(0.1))
        state.clear()
        XCTAssertNil(state.snippet)
        XCTAssertFalse(state.flush(at: t0.addingTimeInterval(1)), "pending text is dropped too")
        XCTAssertEqual(state.receive("hey", at: t0.addingTimeInterval(0.2)), .published, "throttle resets")
    }
}

final class MicWatchdogTests: XCTestCase {
    func testHealthyMicIsLeftAlone() {
        XCTAssertFalse(MicWatchdog.shouldRebuild(secondsSinceAudio: 0.1, consecutiveStalls: 0))
        XCTAssertFalse(MicWatchdog.shouldRebuild(secondsSinceAudio: 4.9, consecutiveStalls: 0))
    }

    func testSilentMicIsRebuiltAfterOneInterval() {
        XCTAssertTrue(MicWatchdog.shouldRebuild(secondsSinceAudio: 5, consecutiveStalls: 0))
        XCTAssertTrue(MicWatchdog.shouldRebuild(secondsSinceAudio: 3600, consecutiveStalls: 0))
    }

    func testRebuildsBackOffWhileAudioStaysAway() {
        XCTAssertEqual(MicWatchdog.stallLimit(consecutiveStalls: 0), 5)
        XCTAssertEqual(MicWatchdog.stallLimit(consecutiveStalls: 1), 10)
        XCTAssertEqual(MicWatchdog.stallLimit(consecutiveStalls: 2), 20)
        XCTAssertFalse(MicWatchdog.shouldRebuild(secondsSinceAudio: 9, consecutiveStalls: 1))
        XCTAssertTrue(MicWatchdog.shouldRebuild(secondsSinceAudio: 10, consecutiveStalls: 1))
    }

    func testBackOffStopsAtOneMinute() {
        XCTAssertEqual(MicWatchdog.stallLimit(consecutiveStalls: 4), 60)
        XCTAssertEqual(MicWatchdog.stallLimit(consecutiveStalls: 500), 60)
        XCTAssertEqual(MicWatchdog.stallLimit(consecutiveStalls: -3), 5)
    }
}
