import CoreGraphics
import TriggerCore

enum KeyPresser {
    /// Whether macOS lets this app press keys.
    static var canPressKeys: Bool { CGPreflightPostEventAccess() }

    /// Shows the system prompt the first time; afterwards it only re-checks.
    @discardableResult
    static func requestKeyAccess() -> Bool { CGRequestPostEventAccess() }

    static func press(_ hotkey: Hotkey) {
        let source = CGEventSource(stateID: .hidSystemState)
        let flags = CGEventFlags(rawValue: hotkey.modifierFlags)
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: hotkey.keyCode, keyDown: keyDown)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }
}
