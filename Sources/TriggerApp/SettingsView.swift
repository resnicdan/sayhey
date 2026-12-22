import AppKit
import SwiftUI
import TriggerCore

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Say a phrase and \(AppInfo.name) opens an app or a link, or presses a shortcut.")
                        .foregroundStyle(.secondary)
                    let issues = model.issues
                    ForEach(model.triggers) { trigger in
                        TriggerRow(
                            model: model,
                            runningApps: model.runningApps,
                            trigger: trigger,
                            keysAllowed: model.permissions.keys == .granted,
                            failure: model.lastFailure?.triggerID == trigger.id ? model.lastFailure?.message : nil,
                            savedIssues: issues[trigger.id] ?? [])
                    }
                    if model.triggers.isEmpty {
                        Text("No triggers yet. Add one to start listening.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 24)
                    }
                    Button {
                        model.addTrigger()
                    } label: {
                        Label("Add Trigger", systemImage: "plus")
                    }
                }
                .padding(20)
            }
            Divider()
            LastHeardView(heard: model.heard)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .frame(minWidth: 520, minHeight: 360)
    }
}

/// One trigger. Phrase, alternates and link edit a draft that is saved on Return, when the field
/// loses focus, or together with any other change to the row; everything else is saved immediately.
private struct TriggerRow: View {
    let model: AppModel
    @ObservedObject var runningApps: RunningApps
    let trigger: Trigger
    let keysAllowed: Bool
    let failure: String?
    let savedIssues: [TriggerIssue]

    private enum Field { case phrase, alternates, link }

    @State private var phraseDraft: String
    @State private var alternatesDraft: String
    @State private var linkDraft: String
    @FocusState private var focus: Field?
    /// Each other kind's last value, restored when switching back.
    @State private var stashedApp: AppTarget?
    @State private var stashedShortcut: Hotkey?
    @State private var stashedLink: String?

    init(
        model: AppModel, runningApps: RunningApps, trigger: Trigger, keysAllowed: Bool,
        failure: String?, savedIssues: [TriggerIssue]
    ) {
        self.model = model
        self.runningApps = runningApps
        self.trigger = trigger
        self.keysAllowed = keysAllowed
        self.failure = failure
        self.savedIssues = savedIssues
        _phraseDraft = State(initialValue: trigger.phrase)
        _alternatesDraft = State(initialValue: trigger.alternates.joined(separator: ", "))
        _linkDraft = State(initialValue: Self.linkText(trigger.action) ?? "")
    }

    /// The link's text for a link action, "" when none is entered yet, else nil.
    private static func linkText(_ action: TriggerAction) -> String? {
        if case .openLink(let link) = action { return link ?? "" }
        return nil
    }

    private var draft: Trigger {
        var draft = trigger
        draft.phrase = phraseDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.alternates = TriggerValidation.parseAlternates(alternatesDraft)
        if case .openLink = trigger.action {
            let link = linkDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            draft.action = .openLink(link.isEmpty ? nil : link)
        }
        return draft
    }

    private var isDirty: Bool {
        draft.phrase != trigger.phrase || draft.alternates != trigger.alternates || draft.action != trigger.action
    }

    private var issues: [TriggerIssue] {
        isDirty ? model.issues(previewing: draft) : savedIssues
    }

    /// Saves the pending phrase, alternates and link, then applies `change` in the same save. Clicking
    /// another control doesn't move focus, so every control saves the drafts this way.
    private func commit(then change: ((inout Trigger) -> Void)? = nil) {
        let draft = draft
        if isDirty || change != nil {
            model.modify(trigger.id) {
                $0.phrase = draft.phrase
                $0.alternates = draft.alternates
                $0.action = draft.action
                change?(&$0)
            }
        }
        alternatesDraft = draft.alternates.joined(separator: ", ")
        if let link = Self.linkText(draft.action) { linkDraft = link }
    }

    var body: some View {
        GroupBox {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Text("Phrase").gridColumnAlignment(.trailing)
                    HStack {
                        TextField("Hey Skydive", text: $phraseDraft)
                            .textFieldStyle(.roundedBorder)
                            .focused($focus, equals: .phrase)
                            .onSubmit { commit() }
                        Toggle("On", isOn: Binding(
                            get: { trigger.isEnabled },
                            set: { on in commit { $0.isEnabled = on } }))
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .help(trigger.isEnabled ? "Turn this trigger off" : "Turn this trigger on")
                        Button { model.removeTrigger(trigger.id) } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove this trigger")
                    }
                }
                GridRow {
                    Text("Action")
                    Picker("Action", selection: kindBinding) {
                        Text("Open app").tag(TriggerAction.Kind.openApp)
                        Text("Press shortcut").tag(TriggerAction.Kind.pressShortcut)
                        Text("Open link").tag(TriggerAction.Kind.openLink)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                GridRow {
                    switch trigger.action {
                    case .openApp(let app):
                        Text("Opens")
                        appChooser(app)
                    case .pressShortcut(let hotkey):
                        Text("Presses")
                        shortcutChooser(hotkey)
                    case .openLink:
                        Text("Opens")
                        linkField
                    }
                }
                GridRow {
                    Text("Also accept")
                    VStack(alignment: .leading, spacing: 2) {
                        TextField("Other spellings, separated by commas", text: $alternatesDraft)
                            .textFieldStyle(.roundedBorder)
                            .focused($focus, equals: .alternates)
                            .onSubmit { commit() }
                        Text("Add what \u{201C}Last heard\u{201D} shows when your phrase is misheard.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if !issues.isEmpty {
                    GridRow {
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(issues, id: \.self) { issue in
                                Label(issue.message, systemImage: issue.isError ? "exclamationmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(issue.isError ? Color.red : Color.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .padding(6)
        }
        .opacity(trigger.isEnabled ? 1 : 0.6)
        .onChange(of: focus) { old, new in
            if old != nil && new != old { commit() }
        }
        .onChange(of: trigger.phrase) { _, phrase in
            if focus != .phrase { phraseDraft = phrase }
        }
        .onChange(of: trigger.alternates) { _, alternates in
            if focus != .alternates { alternatesDraft = alternates.joined(separator: ", ") }
        }
        .onChange(of: trigger.action) { _, action in
            if focus != .link, let link = Self.linkText(action) { linkDraft = link }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if focus != nil { commit() }
        }
        .onDisappear { commit() }
    }

    private var kindBinding: Binding<TriggerAction.Kind> {
        Binding(
            get: { trigger.action.kind },
            set: { kind in
                guard kind != trigger.action.kind else { return commit() }
                switch draft.action {
                case .openApp(let app): stashedApp = app
                case .pressShortcut(let hotkey): stashedShortcut = hotkey
                case .openLink(let link): stashedLink = link
                }
                let next: TriggerAction
                switch kind {
                case .openApp: next = .openApp(stashedApp)
                case .pressShortcut: next = .pressShortcut(stashedShortcut)
                case .openLink:
                    next = .openLink(stashedLink)
                    linkDraft = stashedLink ?? ""
                }
                commit { $0.action = next }
            })
    }

    private func appChooser(_ app: AppTarget?) -> some View {
        let choices = runningApps.choices(including: app)
        let notInstalled = app.map { $0.isComplete && AppOpener.url(for: $0) == nil } ?? false
        return VStack(alignment: .leading, spacing: 2) {
            Picker("App", selection: Binding(
                get: { app?.bundleID ?? "" },
                set: { id in
                    guard let choice = choices.first(where: { $0.bundleID == id }) else { return commit() }
                    commit { $0.action = .openApp(choice) }
                })
            ) {
                if app?.isComplete != true {
                    Text("Choose an App\u{2026}").tag("")
                }
                ForEach(choices, id: \.bundleID) { choice in
                    Label {
                        Text(choice.name)
                    } icon: {
                        Image(nsImage: runningApps.icon(for: choice))
                    }
                    .tag(choice.bundleID)
                }
            }
            .labelsHidden()
            .fixedSize()
            if let app, notInstalled {
                Label(AppOpener.notInstalledMessage(app), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Don\u{2019}t see it? Open the app first.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let failure, !(notInstalled && failure == app.map(AppOpener.notInstalledMessage)) {
                failureLabel(failure)
            }
        }
    }

    private func shortcutChooser(_ hotkey: Hotkey?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ShortcutRecorder(hotkey: hotkey) { hotkey in
                commit { $0.action = .pressShortcut(hotkey) }
            }
            if keysAllowed {
                Text("Uses the key-press permission you allowed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("Needs an extra macOS permission, and macOS\u{2019}s warning for it is broad.")
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Set Up\u{2026}", action: model.showPermissions)
                        .buttonStyle(.link)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if let failure {
                failureLabel(failure)
            }
        }
    }

    private var linkField: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("Paste a link, e.g. https://meet.new", text: $linkDraft)
                .textFieldStyle(.roundedBorder)
                .focused($focus, equals: .link)
                .onSubmit { commit() }
            Text("Opens in whichever app handles it. No extra permission needed.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let failure {
                failureLabel(failure)
            }
        }
    }

    private func failureLabel(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.caption)
            .foregroundStyle(Color.red)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct LastHeardView: View {
    @ObservedObject var heard: LastHeardModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "ear")
                .foregroundStyle(.secondary)
            Text("Last heard:")
                .foregroundStyle(.secondary)
            if let snippet = heard.snippet {
                Text("\u{201C}\(snippet.text)\u{201D}")
                    .lineLimit(2)
                    .truncationMode(.head)
                    .textSelection(.enabled)
                Spacer()
                Text(snippet.date, style: .time)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Nothing right now")
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .font(.callout)
        .help("The last few words heard, kept in memory for up to \(Int(LastHeardState.lifetime)) seconds so you can tune your phrase. Never saved.")
    }
}
