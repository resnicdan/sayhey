import SwiftUI
import TriggerCore

struct WelcomeView: View {
    @ObservedObject var model: AppModel
    let onDone: () -> Void

    private var name: String { AppInfo.name }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(.tint)
                    Image(nsImage: MenuGlyph.listening.image(size: 30))
                        .renderingMode(.template)
                        .foregroundStyle(.white)
                }
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Welcome to \(name)").font(.title2.bold())
                    Text("Say \u{201C}Hey Skydive\u{201D}, or any phrase you choose, and \(name) opens the app or presses the shortcut for you.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("What it never does").font(.headline)
                Promise(symbol: "waveform.slash", text: "Speech is turned into text on this Mac by Apple\u{2019}s built-in speech engine. \(name) never saves audio or text.")
                Promise(symbol: "network.slash", text: "\(name) has no network permission: macOS blocks it from opening any connection.")
                Promise(symbol: "headphones", text: "Never uses Bluetooth mics, so your headphones keep full sound quality.")
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Permissions").font(.headline)
                Text("\(name) needs these two to listen.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                PermissionRow(
                    title: "Microphone",
                    detail: "To hear your wake phrase.",
                    state: model.permissions.microphone,
                    action: model.requestMicrophone)
                PermissionRow(
                    title: "Speech Recognition",
                    detail: "To turn what it hears into text, on this Mac.",
                    state: model.permissions.speech,
                    action: model.requestSpeech)
            }

            if model.needsKeyAccess {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Only for shortcut triggers").font(.headline)
                    PermissionRow(
                        title: "Press Keys",
                        detail: "Needed only because a trigger presses a shortcut. macOS has a single switch for letting an app press keys in other apps, so its warning for it is broad. In System Settings, turn on \(name) under \(Permissions.keyPaneName). Triggers that open an app don\u{2019}t need it.",
                        state: model.permissions.keys,
                        action: model.requestKeys)
                    if model.permissions.keys != .granted && Permissions.keysRequested {
                        Text("Already turned it on? macOS applies it after \(name) relaunches.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            LoginItemRow(model: model)

            HStack(alignment: .firstTextBaseline) {
                if model.relaunchUseful {
                    Button("Relaunch \(name)") { model.relaunch(reopenWelcome: true) }
                        .help("Needed once after allowing key presses")
                }
                if let error = model.relaunchError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(Color.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}

private struct LoginItemRow: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Start \(AppInfo.name) at login", isOn: Binding(
                get: { model.loginItem != .off },
                set: { model.setStartAtLogin($0) }))
            if model.loginItem == .needsApproval {
                HStack(spacing: 6) {
                    Text("Needs approval in System Settings \u{2192} General \u{2192} Login Items.")
                    Button("Open\u{2026}", action: LoginItem.openSystemSettings)
                        .buttonStyle(.link)
                }
                .font(.caption)
                .foregroundStyle(Color.orange)
            }
            if let error = model.loginItemError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Color.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct Promise: View {
    let symbol: String
    let text: String

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 20)
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let state: PermissionState
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .font(.title3)
                .frame(width: 22)
                .accessibilityLabel(statusText)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            switch state {
            case .granted:
                Text("Allowed").foregroundStyle(.secondary)
            case .notDetermined:
                Button("Allow\u{2026}", action: action)
            case .denied:
                Button("Open Settings\u{2026}", action: action)
            }
        }
    }

    private var symbol: String {
        switch state {
        case .granted: return "checkmark.circle.fill"
        case .denied: return "xmark.circle.fill"
        case .notDetermined: return "circle.dashed"
        }
    }

    private var color: Color {
        switch state {
        case .granted: return .green
        case .denied: return .red
        case .notDetermined: return .secondary
        }
    }

    private var statusText: String {
        switch state {
        case .granted: return "Allowed"
        case .denied: return "Not allowed"
        case .notDetermined: return "Not set up"
        }
    }
}
