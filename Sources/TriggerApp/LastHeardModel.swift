import Foundation
import TriggerCore

/// The tail of the latest transcript, in memory only, for "Last heard". Separate from AppModel
/// so partial results re-render only the views that show it.
final class LastHeardModel: ObservableObject {
    @Published private(set) var snippet: HeardSnippet?

    private var state = LastHeardState()
    private var flushTimer: Timer?
    private var expiryTimer: Timer?

    func receive(_ text: String) {
        switch state.receive(text, at: Date()) {
        case .published:
            publish()
        case .deferred(let date):
            guard flushTimer == nil else { return }
            flushTimer = Timer.scheduledTimer(withTimeInterval: max(date.timeIntervalSinceNow, 0), repeats: false) {
                [weak self] _ in
                guard let self else { return }
                self.flushTimer = nil
                if self.state.flush(at: Date()) { self.publish() }
            }
        case .ignored:
            break
        }
    }

    func clear() {
        flushTimer?.invalidate()
        flushTimer = nil
        expiryTimer?.invalidate()
        expiryTimer = nil
        state.clear()
        if snippet != nil { snippet = nil }
    }

    private func publish() {
        snippet = state.snippet
        expiryTimer?.invalidate()
        guard let expiry = state.expiry else { return }
        expiryTimer = Timer.scheduledTimer(withTimeInterval: max(expiry.timeIntervalSinceNow, 0), repeats: false) {
            [weak self] _ in
            guard let self else { return }
            self.expiryTimer = nil
            if self.state.expire(at: Date()) { self.snippet = nil }
        }
    }
}
