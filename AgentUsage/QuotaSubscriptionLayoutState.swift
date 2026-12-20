import Foundation

@MainActor
final class QuotaSubscriptionLayoutState {
    private let preferences: QuotaConsentPreferences
    private var layout = QuotaSubscriptionLayout()
    private var hasStored = false
    private var writable = true
    private(set) var issue: String?

    var presentation: QuotaSubscriptionLayout {
        self.layout
    }

    init(preferences: QuotaConsentPreferences) {
        self.preferences = preferences
        do {
            if let record = try preferences.subscriptionLayout() {
                self.layout = QuotaSubscriptionLayout(record: record)
                self.hasStored = true
            }
        } catch {
            self.writable = false
            self.issue = "Saved subscription layout could not be read and was left unchanged."
        }
    }

    func register(_ token: String, defaultVisible: Bool) -> Bool {
        guard let id = QuotaSubscriptionID(token: token), id.isPersistent else {
            return defaultVisible
        }
        var updated = self.layout
        let outcome = updated.ensure(
            token,
            defaultVisible: defaultVisible,
            sorted: !self.hasStored
        )
        guard outcome.inserted else {
            return outcome.visible
        }
        self.layout = updated
        if self.hasStored {
            self.persist()
        }
        return outcome.visible
    }

    @discardableResult
    func setVisible(_ visible: Bool, token: String) -> Bool {
        guard let id = QuotaSubscriptionID(token: token), id.isPersistent else {
            return false
        }
        var updated = self.layout
        guard updated.setVisible(visible, token: token) else {
            return false
        }
        self.layout = updated
        self.persist()
        return true
    }

    func remove(_ token: String) {
        guard let id = QuotaSubscriptionID(token: token), id.isPersistent else {
            return
        }
        var updated = self.layout
        guard updated.remove(token) else {
            return
        }
        self.layout = updated
        if self.hasStored {
            self.persist()
        }
    }

    @discardableResult
    func move(_ token: String, _ move: QuotaSubscriptionMove) -> Bool {
        guard let id = QuotaSubscriptionID(token: token), id.isPersistent else {
            return false
        }
        var updated = self.layout
        guard updated.moveVisible(token, move) else {
            return false
        }
        self.layout = updated
        self.persist()
        return true
    }

    private func persist() {
        guard self.writable else {
            return
        }
        do {
            try self.preferences.saveSubscriptionLayout(self.layout.record)
            self.hasStored = true
        } catch {
            self.writable = false
            self.issue = "Saved subscription layout could not be updated."
        }
    }
}
