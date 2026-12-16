import AppKit
import Combine
import SwiftUI
import TriggerCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    private var subscriptions = Set<AnyCancellable>()

    private let welcomeShownKey = "welcomeShown"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.mainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        menu.delegate = self
        statusItem.menu = menu

        model.$listenerState.combineLatest(model.$flash)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state, flash in self?.refreshIcon(state, flash) }
            .store(in: &subscriptions)
        model.onShowPermissions = { [weak self] in self?.showWelcome() }

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.model.listener.stop()
            self?.model.heard.clear()
        }
        workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.model.startListening(prompting: false)
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.model.listener.devicesChanged() }

        model.startListening(prompting: false)

        let defaults = UserDefaults.standard
        let unanswered = model.permissions.microphone == .notDetermined || model.permissions.speech == .notDetermined
        if !defaults.bool(forKey: welcomeShownKey) || defaults.bool(forKey: "reopenWelcome") || unanswered {
            defaults.set(false, forKey: "reopenWelcome")
            showWelcome()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.refreshPermissions()
    }

    // MARK: - Icon

    private func refreshIcon(_ state: ListenerState, _ flash: Flash?) {
        let glyph: MenuGlyph
        let description: String
        switch flash {
        case .matched:
            glyph = .matched
            description = "Heard it"
        case .failed:
            glyph = .problem
            description = "Heard it, but couldn\u{2019}t do it"
        case nil:
            switch state {
            case .off: glyph = .paused; description = "\(AppInfo.name) is paused"
            case .starting, .listening: glyph = .listening; description = "\(AppInfo.name) is listening"
            case .noPhrases: glyph = .paused; description = "\(AppInfo.name) has no wake phrases on"
            case .noMicrophone, .blocked: glyph = .problem; description = "\(AppInfo.name) needs attention"
            }
        }
        guard let button = statusItem.button else { return }
        button.image = glyph.image(description: description)
        button.title = ""
        button.toolTip = description
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        model.refreshPermissions()
        menu.removeAllItems()
        menu.addItem(disabled(statusText))
        if let heard = model.heard.snippet {
            menu.addItem(disabled("Last heard: \u{201C}\(Self.truncated(heard.text))\u{201D}"))
        }
        if let fired = model.lastTriggered {
            let time = fired.date.formatted(date: .omitted, time: .shortened)
            menu.addItem(disabled("Last triggered: \(fired.text), \(time)"))
        }
        if let failure = model.lastFailure {
            menu.addItem(disabled(failure.message))
        }
        menu.addItem(.separator())

        let listen = item("Listen for Wake Phrases", #selector(toggleListen))
        listen.state = model.listenEnabled ? .on : .off
        menu.addItem(listen)
        menu.addItem(item("Settings\u{2026}", #selector(openSettings), key: ","))

        let needsApproval = model.loginItem == .needsApproval
        let login = item(needsApproval ? "Start at Login (Needs Approval)" : "Start at Login", #selector(toggleLogin))
        login.state = model.loginItem == .on ? .on : (needsApproval ? .mixed : .off)
        menu.addItem(login)
        if let error = model.loginItemError {
            menu.addItem(disabled(error))
        }

        let permissionsTitle = model.setupComplete ? "Welcome & Permissions\u{2026}" : "Finish Setup\u{2026}"
        menu.addItem(item(permissionsTitle, #selector(openWelcome)))
        menu.addItem(.separator())
        menu.addItem(item("Quit \(AppInfo.name)", #selector(quit), key: "q"))
    }

    private var statusText: String {
        switch model.listenerState {
        case .off: return "Paused"
        case .starting: return "Starting\u{2026}"
        case .listening(let device): return "Listening on \(device)"
        case .noMicrophone: return "No usable mic (Bluetooth mics are skipped)"
        case .noPhrases: return "No wake phrases turned on"
        case .blocked(let reason): return reason
        }
    }

    static func truncated(_ text: String, limit: Int = 40) -> String {
        text.count <= limit ? text : "\u{2026}" + text.suffix(limit - 1)
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    @objc private func toggleListen() {
        model.setListening(!model.listenEnabled)
    }

    @objc private func toggleLogin() {
        model.setStartAtLogin(model.loginItem == .off)
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            settingsWindow = makeWindow(
                title: "\(AppInfo.name) Settings",
                content: SettingsView(model: model),
                resizable: true)
            settingsWindow?.setContentSize(NSSize(width: 580, height: 560))
            settingsWindow?.center()
        }
        model.runningApps.refresh()
        present(settingsWindow)
    }

    @objc private func openWelcome() {
        showWelcome()
    }

    private func showWelcome() {
        UserDefaults.standard.set(true, forKey: welcomeShownKey)
        if welcomeWindow == nil {
            welcomeWindow = makeWindow(
                title: "Welcome to \(AppInfo.name)",
                content: WelcomeView(model: model) { [weak self] in self?.closeWelcome() },
                resizable: false)
            welcomeWindow?.center()
            NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: welcomeWindow, queue: .main
            ) { [weak self] _ in self?.model.stopPermissionPolling() }
        }
        model.startPermissionPolling()
        present(welcomeWindow)
    }

    private func closeWelcome() {
        welcomeWindow?.close()
    }

    private func makeWindow<Content: View>(title: String, content: Content, resizable: Bool) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.title = title
        window.styleMask = resizable
            ? [.titled, .closable, .miniaturizable, .resizable]
            : [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.collectionBehavior.insert(.moveToActiveSpace)
        return window
    }

    /// Shows the window in front even when the app isn't active, e.g. after a voice match.
    private func present(_ window: NSWindow?) {
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    /// Hidden main menu so standard editing shortcuts work in text fields.
    private static func mainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit \(AppInfo.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        return main
    }
}
