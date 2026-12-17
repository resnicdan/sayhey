import Foundation

/// What to do when a phrase matches.
public struct FireTarget: Equatable, Sendable {
    public let trigger: Trigger
    public let action: ReadyAction
}

public enum Firing {
    /// The trigger with `id` and its action, only if it is still enabled, error-free and its
    /// action is complete.
    public static func target(for id: UUID, in triggers: [Trigger]) -> FireTarget? {
        guard let trigger = TriggerValidation.active(triggers).first(where: { $0.id == id }),
              let action = trigger.action.ready
        else { return nil }
        return FireTarget(trigger: trigger, action: action)
    }

    /// Whether any enabled trigger presses a valid recorded shortcut, the only action that needs
    /// key access. Decides whether the key-press setup is shown.
    public static func needsKeyAccess(_ triggers: [Trigger]) -> Bool {
        triggers.contains { trigger in
            guard trigger.isEnabled, case .pressShortcut = trigger.action.ready else { return false }
            return true
        }
    }

    /// What asking for key access should do: nothing unless `needsKeyAccess`, macOS's prompt the
    /// first time, System Settings after that.
    public static func keyAccessRequest(_ triggers: [Trigger], alreadyRequested: Bool) -> KeyAccessRequest {
        guard needsKeyAccess(triggers) else { return .none }
        return alreadyRequested ? .openSettings : .prompt
    }
}

/// The step taken when the user asks to allow key presses.
public enum KeyAccessRequest: Equatable, Sendable {
    case none
    /// Show macOS's key-access prompt.
    case prompt
    /// Open the key-access pane in System Settings.
    case openSettings
}

/// Where to open an app from.
public enum AppLocation {
    /// The bundle URL of a running instance with exactly `bundleID`, else `installed()`.
    public static func url(
        for bundleID: String,
        running: [(bundleID: String?, url: URL?)],
        installed: () -> URL?
    ) -> URL? {
        if let url = running.first(where: { $0.bundleID == bundleID && $0.url != nil })?.url {
            return url
        }
        return installed()
    }
}

/// Choices for the app picker.
public enum AppChoices {
    /// Running apps, one per bundle id and sorted by name, plus `chosen` when it isn't running.
    /// `ownBundleID` is left out.
    public static func list(running: [AppTarget], chosen: AppTarget?, ownBundleID: String?) -> [AppTarget] {
        var seen = Set<String>()
        var result: [AppTarget] = []
        for app in running where app.isComplete && app.bundleID != ownBundleID {
            if seen.insert(app.bundleID).inserted { result.append(app) }
        }
        if let chosen, chosen.isComplete, seen.insert(chosen.bundleID).inserted {
            result.append(chosen)
        }
        return result.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.bundleID < $1.bundleID : order == .orderedAscending
        }
    }
}

/// Whether speech recognition can run on this Mac right now, on-device only.
public enum OnDeviceSpeech {
    /// A message saying why recognition can't run on-device, or nil when it can.
    public static func problem(hasRecognizer: Bool, isAvailable: Bool, supportsOnDevice: Bool) -> String? {
        guard hasRecognizer else { return "Speech recognition isn\u{2019}t available for English (US)" }
        guard isAvailable else { return "Speech recognition is unavailable right now" }
        guard supportsOnDevice else { return "On-device speech recognition isn\u{2019}t available on this Mac" }
        return nil
    }
}

/// Decides when a mic stream that has gone silent should be rebuilt.
public enum MicWatchdog {
    /// Seconds between checks; a healthy mic delivers audio many times within one.
    public static let interval: TimeInterval = 5

    /// Seconds without audio before a rebuild. Doubles after each rebuild that didn't bring
    /// audio back, up to a minute.
    public static func stallLimit(consecutiveStalls: Int) -> TimeInterval {
        min(interval * pow(2, Double(max(consecutiveStalls, 0))), 60)
    }

    public static func shouldRebuild(secondsSinceAudio: TimeInterval, consecutiveStalls: Int) -> Bool {
        secondsSinceAudio >= stallLimit(consecutiveStalls: consecutiveStalls)
    }
}
