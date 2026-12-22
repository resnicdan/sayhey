import AppKit
import TriggerCore

enum AppOpener {
    /// The running copy of the app if there is one, else the copy LaunchServices picks.
    static func url(for app: AppTarget) -> URL? {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID)
            .map { (bundleID: $0.bundleIdentifier, url: $0.bundleURL) }
        return AppLocation.url(for: app.bundleID, running: running) {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID)
        }
    }

    static func notInstalledMessage(_ app: AppTarget) -> String {
        "\(app.name) isn\u{2019}t installed on this Mac."
    }

    /// Opens and activates the app, the same as clicking its Dock icon. Calls `done` on the
    /// main queue with nil on success or a message saying what went wrong.
    static func open(_ app: AppTarget, done: @escaping (String?) -> Void) {
        guard let url = url(for: app) else {
            log.error("open app: \(app.bundleID, privacy: .private) is not installed")
            return done(notInstalledMessage(app))
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            let message = error.map { "Couldn\u{2019}t open \(app.name): \($0.localizedDescription)" }
            if let error {
                log.error("open app failed: \(error.localizedDescription, privacy: .private)")
            }
            DispatchQueue.main.async { done(message) }
        }
    }
}

enum LinkOpener {
    static func failureMessage(_ label: String) -> String {
        "Couldn\u{2019}t open \(label)."
    }

    /// Hands the link to macOS. Returns nil on success or a message saying what went wrong.
    static func open(_ url: URL) -> String? {
        guard NSWorkspace.shared.open(url) else {
            log.error("open link failed: \(url.absoluteString, privacy: .private)")
            return failureMessage(LinkTarget.label(url))
        }
        return nil
    }
}

/// Regular apps that are running now, for the app picker. Updates as apps launch and quit.
final class RunningApps: ObservableObject {
    @Published private(set) var apps: [AppTarget] = []
    private var icons: [String: NSImage] = [:]
    private var observers: [NSObjectProtocol] = []

    init() {
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refresh()
            })
        }
    }

    deinit {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
    }

    func refresh() {
        var running: [AppTarget] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier else { continue }
            running.append(AppTarget(bundleID: id, name: app.localizedName ?? id))
            if icons[id] == nil, let icon = app.icon { icons[id] = Self.small(icon) }
        }
        if running != apps { apps = running }
    }

    /// The picker's choices: running apps plus `chosen`, sorted by name.
    func choices(including chosen: AppTarget?) -> [AppTarget] {
        AppChoices.list(running: apps, chosen: chosen, ownBundleID: Bundle.main.bundleIdentifier)
    }

    /// A menu-sized icon for the app, or a generic one when it can't be found.
    func icon(for app: AppTarget) -> NSImage {
        if let icon = icons[app.bundleID] { return icon }
        guard let url = AppOpener.url(for: app) else {
            return Self.small(NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage())
        }
        let icon = Self.small(NSWorkspace.shared.icon(forFile: url.path))
        icons[app.bundleID] = icon
        return icon
    }

    private static func small(_ image: NSImage) -> NSImage {
        let copy = (image.copy() as? NSImage) ?? image
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }
}
