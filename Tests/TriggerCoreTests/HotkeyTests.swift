import XCTest
@testable import TriggerCore

final class HotkeyTests: XCTestCase {
    func testDropsNonModifierBits() {
        XCTAssertEqual(Hotkey(keyCode: 49, modifierFlags: (1 << 18) | (1 << 23)).modifierFlags, 1 << 18)
    }

    func testDisplayStrings() {
        XCTAssertEqual(Hotkey(keyCode: KeyCode.space, modifierFlags: Hotkey.control).displayString, "⌃Space")
        XCTAssertEqual(Hotkey(keyCode: 2, modifierFlags: Hotkey.command | Hotkey.shift).displayString, "⇧⌘D")
        XCTAssertEqual(Hotkey(keyCode: 0, modifierFlags: Hotkey.modifierMask).displayString, "⌃⌥⇧⌘A")
        XCTAssertEqual(Hotkey(keyCode: 96, modifierFlags: 0).displayString, "F5")
        XCTAssertEqual(Hotkey(keyCode: 36, modifierFlags: Hotkey.option).displayString, "⌥↩")
        XCTAssertEqual(Hotkey(keyCode: 123, modifierFlags: Hotkey.control).displayString, "⌃←")
        XCTAssertEqual(Hotkey(keyCode: 18, modifierFlags: Hotkey.command).displayString, "⌘1")
        XCTAssertEqual(Hotkey(keyCode: 93, modifierFlags: Hotkey.command).displayString, "⌘Key 93")
    }

    func testKeyNames() {
        XCTAssertEqual(KeyCode.name(49), "Space")
        XCTAssertEqual(KeyCode.name(53), "⎋")
        XCTAssertEqual(KeyCode.name(122), "F1")
        XCTAssertEqual(KeyCode.name(90), "F20")
        XCTAssertEqual(KeyCode.name(89), "Keypad 7")
        let letters = (0...50).compactMap { KeyCode.names[UInt16($0)] }.filter { $0.count == 1 && $0.first!.isLetter }
        XCTAssertEqual(Set(letters).count, 26, "every letter has exactly one key code")
    }

    func testFunctionKeyTableIsComplete() {
        XCTAssertEqual(Set(KeyCode.functionKeys.values), Set(1...20))
        for code in KeyCode.functionKeys.keys {
            XCTAssertNil(KeyCode.names[code], "F-key \(code) is not also a named key")
        }
    }

    func testValidShortcuts() {
        XCTAssertTrue(Hotkey(keyCode: KeyCode.space, modifierFlags: Hotkey.control).isValidShortcut)
        XCTAssertTrue(Hotkey(keyCode: 96, modifierFlags: 0).isValidShortcut, "F5 alone")
        XCTAssertFalse(Hotkey(keyCode: 0, modifierFlags: 0).isValidShortcut, "A alone")
        XCTAssertFalse(Hotkey(keyCode: 49, modifierFlags: 0).isValidShortcut, "Space alone")
        XCTAssertFalse(Hotkey(keyCode: 55, modifierFlags: Hotkey.command).isValidShortcut, "Command key itself")
        XCTAssertFalse(Hotkey(keyCode: 63, modifierFlags: 0).isValidShortcut, "Fn key itself")
        XCTAssertFalse(Hotkey(keyCode: 200, modifierFlags: Hotkey.command).isValidShortcut)
    }

    func testCodableRoundTrip() throws {
        let hotkey = Hotkey(keyCode: 2, modifierFlags: Hotkey.command | Hotkey.shift)
        let data = try JSONEncoder().encode(hotkey)
        XCTAssertEqual(try JSONDecoder().decode(Hotkey.self, from: data), hotkey)
    }

    func testDecodingMasksModifierBits() throws {
        let data = Data(#"{"keyCode":2,"modifierFlags":1048832}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(Hotkey.self, from: data).modifierFlags, Hotkey.command)
    }
}
