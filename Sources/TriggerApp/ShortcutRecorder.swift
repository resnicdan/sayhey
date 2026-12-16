import AppKit
import SwiftUI
import TriggerCore

/// A button that records the next key combination pressed while it is active.
struct ShortcutRecorder: View {
    let hotkey: Hotkey?
    let onRecord: (Hotkey) -> Void

    @State private var hint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            RecorderField(hotkey: hotkey, onRecord: onRecord, onHint: { hint = $0 })
                .fixedSize()
            if let hint {
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct RecorderField: NSViewRepresentable {
    let hotkey: Hotkey?
    let onRecord: (Hotkey) -> Void
    let onHint: (String?) -> Void

    func makeNSView(context: Context) -> RecorderButton {
        RecorderButton()
    }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.onRecord = onRecord
        button.onHint = onHint
        button.hotkey = hotkey
    }

    static func dismantleNSView(_ button: RecorderButton, coordinator: ()) {
        button.stop()
    }
}

/// Records while it is first responder in the key window. Only one recorder records at a time.
final class RecorderButton: NSButton {
    private static weak var active: RecorderButton?

    var onRecord: ((Hotkey) -> Void)?
    var onHint: ((String?) -> Void)?
    var hotkey: Hotkey? {
        didSet { if hotkey != oldValue { updateTitle() } }
    }

    private(set) var isRecording = false
    private var keyMonitor: Any?
    private var mouseMonitor: Any?
    private var resignObserver: NSObjectProtocol?

    init() {
        super.init(frame: .zero)
        bezelStyle = .rounded
        font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        target = self
        action = #selector(toggle)
        updateTitle()
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        removeMonitors()
    }

    override var acceptsFirstResponder: Bool { true }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: max(size.width, 150), height: size.height)
    }

    override func resignFirstResponder() -> Bool {
        stop()
        return super.resignFirstResponder()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() }
    }

    @objc private func toggle() {
        isRecording ? stop() : start()
    }

    func start() {
        guard let window, !isRecording else { return }
        if let other = Self.active, other !== self { other.stop() }
        guard window.makeFirstResponder(self) else { return }
        Self.active = self
        isRecording = true
        onHint?(nil)
        updateTitle()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isRecordingInKeyWindow, event.window === self.window else { return event }
            self.handle(event)
            return nil
        }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) {
            [weak self] event in
            guard let self, self.isRecording else { return event }
            let inside = event.window === self.window
                && self.bounds.contains(self.convert(event.locationInWindow, from: nil))
            if !inside { self.stop() }
            return event
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in self?.stop() }
    }

    func stop() {
        removeMonitors()
        if Self.active === self { Self.active = nil }
        guard isRecording else { return }
        isRecording = false
        updateTitle()
        let onHint = onHint
        DispatchQueue.main.async { onHint?(nil) }
    }

    private var isRecordingInKeyWindow: Bool {
        guard isRecording, let window else { return false }
        return window.isKeyWindow && window.firstResponder === self
    }

    private func removeMonitors() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
    }

    private func handle(_ event: NSEvent) {
        let candidate = Hotkey(keyCode: event.keyCode, modifierFlags: UInt64(event.modifierFlags.rawValue))
        if event.keyCode == 53 && !candidate.hasModifier {
            onHint?(nil)
            return stop()
        }
        guard candidate.isValidShortcut else {
            onHint?("Include \u{2303}, \u{2325}, \u{21E7} or \u{2318}, or use a function key.")
            return
        }
        onHint?(nil)
        stop()
        onRecord?(candidate)
    }

    private func updateTitle() {
        title = isRecording ? "Type shortcut\u{2026}" : (hotkey?.displayString ?? "Record Shortcut")
        toolTip = isRecording ? "Press the shortcut, or Escape to cancel" : "Click, then press the shortcut to send"
        invalidateIntrinsicContentSize()
    }
}
