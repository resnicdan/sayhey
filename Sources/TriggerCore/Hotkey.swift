import Foundation

/// A key press with modifier flags. The flag bits match both NSEvent and CGEvent.
public struct Hotkey: Equatable, Hashable, Codable, Sendable {
    public let keyCode: UInt16
    public let modifierFlags: UInt64

    public init(keyCode: UInt16, modifierFlags: UInt64) {
        self.keyCode = keyCode
        self.modifierFlags = modifierFlags & Hotkey.modifierMask
    }

    public static let shift: UInt64 = 1 << 17
    public static let control: UInt64 = 1 << 18
    public static let option: UInt64 = 1 << 19
    public static let command: UInt64 = 1 << 20
    public static let modifierMask = shift | control | option | command

    public var hasModifier: Bool { modifierFlags & Hotkey.modifierMask != 0 }

    /// A shortcut worth pressing: at least one modifier, or a function key on its own.
    public var isValidShortcut: Bool {
        guard !KeyCode.isModifier(keyCode), keyCode <= 0x7F else { return false }
        return hasModifier || KeyCode.isFunctionKey(keyCode)
    }

    /// Modifier symbols in Apple's order (⌃⌥⇧⌘) followed by the key, e.g. "⌃Space", "⇧⌘D".
    public var displayString: String {
        var text = ""
        if modifierFlags & Hotkey.control != 0 { text += "⌃" }
        if modifierFlags & Hotkey.option != 0 { text += "⌥" }
        if modifierFlags & Hotkey.shift != 0 { text += "⇧" }
        if modifierFlags & Hotkey.command != 0 { text += "⌘" }
        return text + KeyCode.name(keyCode)
    }

    private enum CodingKeys: String, CodingKey { case keyCode, modifierFlags }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            keyCode: try container.decode(UInt16.self, forKey: .keyCode),
            modifierFlags: try container.decode(UInt64.self, forKey: .modifierFlags))
    }
}

/// macOS virtual key codes (US ANSI positions) and their display names.
public enum KeyCode {
    public static let space: UInt16 = 49

    static let names: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        10: "§", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
        36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`", 51: "⌫", 53: "⎋",
        65: "Keypad .", 67: "Keypad *", 69: "Keypad +", 71: "Keypad Clear", 75: "Keypad /",
        76: "⌅", 78: "Keypad -", 81: "Keypad =",
        82: "Keypad 0", 83: "Keypad 1", 84: "Keypad 2", 85: "Keypad 3", 86: "Keypad 4",
        87: "Keypad 5", 88: "Keypad 6", 89: "Keypad 7", 91: "Keypad 8", 92: "Keypad 9",
        114: "Help", 115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑",
    ]

    static let functionKeys: [UInt16: Int] = [
        122: 1, 120: 2, 99: 3, 118: 4, 96: 5, 97: 6, 98: 7, 100: 8, 101: 9, 109: 10,
        103: 11, 111: 12, 105: 13, 107: 14, 113: 15, 106: 16, 64: 17, 79: 18, 80: 19, 90: 20,
    ]

    /// Shift, Control, Option, Command, Caps Lock and Fn on their own.
    static let modifierKeys: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    public static func name(_ code: UInt16) -> String {
        if let number = functionKeys[code] { return "F\(number)" }
        return names[code] ?? "Key \(code)"
    }

    public static func isFunctionKey(_ code: UInt16) -> Bool { functionKeys[code] != nil }

    public static func isModifier(_ code: UInt16) -> Bool { modifierKeys.contains(code) }
}
