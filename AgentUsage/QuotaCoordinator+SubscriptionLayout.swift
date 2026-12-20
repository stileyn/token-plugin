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

    func isHiddenSetup(_ request: QuotaSetupRequest, replacing target: UUID?) -> Bool {
        if self.subscriptionState.presentation.isHidden(request.subscriptionID) {
            return true
        }
        guard let target, let token = self.connections[target]?.subscriptionID else {
            return false
        }
        return self.subscriptionState.presentation.isHidden(token)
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
        if !visible {
            self.cancelSubscriptionSetup(token)
        }
        guard self.subscriptionState.setVisible(visible, token: token) else {
            return false
        }
        self.objectWillChange.send()
        return true
    }
}
