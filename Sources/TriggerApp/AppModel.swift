import AppKit
import SwiftUI
import TriggerCore

struct Fired: Equatable {
    let text: String
    let date: Date
}

/// A brief menu bar icon after a match.
enum Flash: Equatable {
    case matched, failed
}

/// An action that was due but did not happen.
struct ActionFailure: Equatable {
    let triggerID: UUID
    let message: String
}

/// App state shared by the menu, the Settings window and the Welcome window.
final class AppModel: ObservableObject {
    @Published private(set) var triggers: [Trigger] {
        didSet {
            guard triggers != oldValue else { return }
            store.save(triggers)
            scheduleListenerUpdate()
        }
    }
    @Published private(set) var lastTriggered: Fired?
    @Published private(set) var lastFailure: ActionFailure?
    @Published private(set) var listenerState: ListenerState = .off
    @Published private(set) var permissions = Permissions.current()
    @Published private(set) var flash: Flash?
    @Published private(set) var loginItem = LoginItem.state
    @Published private(set) var loginItemError: String?
    @Published private(set) var relaunchError: String?
    @Published private(set) var keysRequestedThisRun = false
    @Published private(set) var keysGrantedThisRun = false

    /// "Last heard", kept apart so partial results don't re-render every window.
    let heard = LastHeardModel()
    let runningApps = RunningApps()

    /// Opens the Welcome window, e.g. when a shortcut is due before key presses are allowed.
    var onShowPermissions: (() -> Void)?

    let listener = Listener()
    private let store: TriggerStore
    private var pushedTriggers: [Trigger] = []
    private var pendingUpdate: DispatchWorkItem?
    private var permissionTimer: Timer?
    private var flashReset: DispatchWorkItem?

    var listenEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "listen") as? Bool ?? true }
        set {
            objectWillChange.send()
            UserDefaults.standard.set(newValue, forKey: "listen")
        }
    }

    init(store: TriggerStore = TriggerStore()) {
        self.store = store
        triggers = store.load()
        listener.onStateChange = { [weak self] state in
            guard let self else { return }
            self.listenerState = state
            if case .listening = state { return }
            self.heard.clear()
        }
        listener.onHeard = { [weak self] text in self?.heard.receive(text) }
        listener.onMatch = { [weak self] trigger in self?.fire(trigger.id) }
        pushTriggers()
    }

    var issues: [UUID: [TriggerIssue]] { TriggerValidation.issues(triggers) }

    /// Key access matters only while an enabled trigger presses a usable shortcut.
    var needsKeyAccess: Bool { Firing.needsKeyAccess(triggers) }

    /// Whether everything the current triggers need is allowed.
    var setupComplete: Bool {
        permissions.canListen && (!needsKeyAccess || permissions.keys == .granted)
    }

    /// Issues for `draft` as if it replaced the saved trigger with the same id.
    func issues(previewing draft: Trigger) -> [TriggerIssue] {
        TriggerValidation.issues(triggers.map { $0.id == draft.id ? draft : $0 })[draft.id] ?? []
    }

    // MARK: - Listening

    func startListening(prompting: Bool) {
        guard listenEnabled else { return }
        listener.start(prompting: prompting)
    }

    func setListening(_ on: Bool) {
        listenEnabled = on
        on ? listener.start(prompting: true) : listener.stop()
    }

    private func scheduleListenerUpdate() {
        pendingUpdate?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.pushTriggers() }
        pendingUpdate = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func pushTriggers() {
        let active = TriggerValidation.active(triggers)
        guard active != pushedTriggers else { return }
        pushedTriggers = active
        listener.setTriggers(active)
    }

    /// Performs the matched trigger's action if the trigger is still enabled and complete.
    private func fire(_ id: UUID) {
        guard let target = Firing.target(for: id, in: triggers) else {
            log.info("match ignored: trigger no longer active or its action is incomplete")
            if let trigger = triggers.first(where: { $0.id == id }), trigger.isEnabled,
               case .openLink = trigger.action, trigger.action.ready == nil {
                didFail(trigger, TriggerIssue.invalidLink.message)
            }
            return
        }
        let trigger = target.trigger
        switch target.action {
        case .openApp(let app):
            AppOpener.open(app) { [weak self] message in
                guard let self else { return }
                if let message {
                    self.didFail(trigger, message)
                } else {
                    self.didFire(trigger)
                }
            }
        case .pressShortcut(let hotkey):
            guard KeyPresser.canPressKeys else {
                log.error("key access not granted")
                didFail(trigger, "Couldn\u{2019}t press \(hotkey.displayString): key presses aren\u{2019}t allowed yet.")
                onShowPermissions?()
                return
            }
            KeyPresser.press(hotkey)
            didFire(trigger)
        case .openLink(let url):
            if let message = LinkOpener.open(url) {
                didFail(trigger, message)
            } else {
                didFire(trigger)
            }
        }
    }

    private func didFire(_ trigger: Trigger) {
        if lastFailure?.triggerID == trigger.id { lastFailure = nil }
        lastTriggered = Fired(text: trigger.phrase, date: Date())
        show(.matched)
    }

    private func didFail(_ trigger: Trigger, _ message: String) {
        lastFailure = ActionFailure(triggerID: trigger.id, message: message)
        show(.failed)
    }

    /// Shows `kind` in the menu bar for a second.
    private func show(_ kind: Flash) {
        flashReset?.cancel()
        flash = kind
        let reset = DispatchWorkItem { [weak self] in self?.flash = nil }
        flashReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: reset)
    }

    func showPermissions() {
        onShowPermissions?()
    }

    // MARK: - Triggers

    /// Applies `change` to the saved trigger with `id`.
    func modify(_ id: UUID, _ change: (inout Trigger) -> Void) {
        guard let index = triggers.firstIndex(where: { $0.id == id }) else { return }
        var trigger = triggers[index]
        change(&trigger)
        if trigger.action != triggers[index].action, lastFailure?.triggerID == id { lastFailure = nil }
        triggers[index] = trigger
    }

    func addTrigger() {
        triggers.append(Trigger(phrase: ""))
    }

    func removeTrigger(_ id: UUID) {
        if lastFailure?.triggerID == id { lastFailure = nil }
        triggers.removeAll { $0.id == id }
    }

    // MARK: - Permissions

    func refreshPermissions() {
        refreshLoginItem()
        let now = Permissions.current()
        guard now != permissions else { return }
        let couldListen = permissions.canListen
        if now.keys == .granted && permissions.keys != .granted { keysGrantedThisRun = true }
        permissions = now
        if now.canListen && !couldListen, case .blocked = listenerState {
            startListening(prompting: false)
        }
    }

    /// Polls permissions while the Welcome window is open, to notice changes made in System Settings.
    func startPermissionPolling() {
        guard permissionTimer == nil else { return }
        refreshPermissions()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.refreshPermissions()
        }
    }

    func stopPermissionPolling() {
        permissionTimer?.invalidate()
        permissionTimer = nil
    }

    func requestMicrophone() { Permissions.requestMicrophone { [weak self] in self?.refreshPermissions() } }
    func requestSpeech() { Permissions.requestSpeech { [weak self] in self?.refreshPermissions() } }

    /// Never asks for key access unless an enabled trigger presses a usable shortcut.
    func requestKeys() {
        switch Firing.keyAccessRequest(triggers, alreadyRequested: Permissions.keysRequested) {
        case .none:
            return
        case .prompt:
            Permissions.keysRequested = true
            KeyPresser.requestKeyAccess()
        case .openSettings:
            // Asking again keeps the app listed as a recent request in System Settings.
            KeyPresser.requestKeyAccess()
            Permissions.openSettings("Privacy_Accessibility")
        }
        keysRequestedThisRun = true
        refreshPermissions()
    }

    /// A relaunch helps only once key access was requested or granted, and only while a trigger
    /// presses a shortcut; macOS applies the grant on restart.
    var relaunchUseful: Bool {
        needsKeyAccess && (keysRequestedThisRun || keysGrantedThisRun || permissions.keys == .denied)
    }

    /// Starts a fresh copy of the app and quits this one; a new key-press grant needs it.
    func relaunch(reopenWelcome: Bool) {
        relaunchError = nil
        if reopenWelcome { UserDefaults.standard.set(true, forKey: "reopenWelcome") }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                if let error {
                    log.error("relaunch failed: \(error.localizedDescription, privacy: .public)")
                    UserDefaults.standard.set(false, forKey: "reopenWelcome")
                    self.relaunchError = "Couldn\u{2019}t relaunch: \(error.localizedDescription) Quit and reopen \(AppInfo.name) instead."
                    return
                }
                NSApp.terminate(nil)
            }
        }
    }

    // MARK: - Login item

    func refreshLoginItem() {
        let state = LoginItem.state
        if state != loginItem { loginItem = state }
    }

    /// While macOS waits for approval, any change opens the Login Items pane instead.
    func setStartAtLogin(_ on: Bool) {
        refreshLoginItem()
        if loginItem == .needsApproval {
            objectWillChange.send()
            loginItemError = nil
            LoginItem.openSystemSettings()
            return
        }
        do {
            try LoginItem.set(on)
            loginItemError = nil
        } catch {
            log.error("login item: \(error.localizedDescription, privacy: .public)")
            loginItemError = "Couldn\u{2019}t change this: \(error.localizedDescription)"
        }
        refreshLoginItem()
        if on && loginItem == .needsApproval { LoginItem.openSystemSettings() }
    }
}
