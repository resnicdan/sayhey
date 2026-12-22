import AVFoundation
import AppKit
import ServiceManagement
import Speech

enum PermissionState: Equatable {
    case granted, denied, notDetermined
}

struct Permissions: Equatable {
    var microphone: PermissionState
    var speech: PermissionState
    var keys: PermissionState

    var canListen: Bool { microphone == .granted && speech == .granted }

    private static let keysRequestedKey = "keyAccessRequested"

    static var keysRequested: Bool {
        get { UserDefaults.standard.bool(forKey: keysRequestedKey) }
        set { UserDefaults.standard.set(newValue, forKey: keysRequestedKey) }
    }

    static func current() -> Permissions {
        let mic: PermissionState
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: mic = .granted
        case .notDetermined: mic = .notDetermined
        default: mic = .denied
        }
        let speech: PermissionState
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: speech = .granted
        case .notDetermined: speech = .notDetermined
        default: speech = .denied
        }
        let keys: PermissionState = KeyPresser.canPressKeys ? .granted : (keysRequested ? .denied : .notDetermined)
        return Permissions(microphone: mic, speech: speech, keys: keys)
    }

    static func requestMicrophone(_ done: @escaping () -> Void) {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else {
            openSettings("Privacy_Microphone")
            return done()
        }
        AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async(execute: done) }
    }

    static func requestSpeech(_ done: @escaping () -> Void) {
        guard SFSpeechRecognizer.authorizationStatus() == .notDetermined else {
            openSettings("Privacy_SpeechRecognition")
            return done()
        }
        SFSpeechRecognizer.requestAuthorization { _ in DispatchQueue.main.async(execute: done) }
    }

    private static var isMacOS27OrLater: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
    }

    /// Where the key-press permission lives in System Settings.
    static var keyPaneName: String {
        isMacOS27OrLater ? "System & App Protection Override" : "Privacy & Security \u{2192} Accessibility"
    }

    /// How to grant the key-press permission on this macOS version.
    static var keyInstruction: String {
        let name = AppInfo.name
        if isMacOS27OrLater {
            return "Click the button. If System Settings opens, click the + below the list and choose \(name) under Recently Requested. macOS then shows a broad warning: it has a single switch for letting an app press keys in other apps, so the warning covers far more than \(name) does."
        }
        return "macOS has a single switch for letting an app press keys in other apps, so its warning for it is broad. In System Settings, turn on \(name) under \(keyPaneName)."
    }

    static func openSettings(_ anchor: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") else { return }
        NSWorkspace.shared.open(url)
    }
}

enum LoginItem {
    enum State: Equatable {
        case on, off, needsApproval
    }

    static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        default: return .off
        }
    }

    static func set(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            try service.register()
        } else {
            try service.unregister()
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
