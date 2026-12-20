import Foundation

extension QuotaCoordinator {
    var subscriptionLayout: QuotaSubscriptionLayout {
        self.subscriptionState.presentation
    }

    var subscriptionLayoutIssue: String? {
        self.subscriptionState.issue
    }

    @discardableResult
    func moveSubscription(_ token: String, _ move: QuotaSubscriptionMove) -> Bool {
        guard self.subscriptionState.move(token, move) else {
            return false
        }
        self.objectWillChange.send()
        return true
    }

    @discardableResult
    func setSubscriptionVisible(_ visible: Bool, token: String) -> Bool {
        if let state = self.connections.values.first(where: { $0.subscriptionID == token }) {
            guard state.isVisible != visible else {
                return false
            }
            self.setVisible(visible, id: state.id)
            return self.connections[state.id]?.isVisible == visible
        }
        guard self.subscriptionState.setVisible(visible, token: token) else {
            return false
        }
        self.objectWillChange.send()
        return true
    }
}
