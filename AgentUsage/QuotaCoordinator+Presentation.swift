import Foundation

extension QuotaCoordinator {
    var orderedConnections: [QuotaConnectionState] {
        var positions: [String: Int] = [:]
        for (index, token) in self.subscriptionLayout.order.enumerated() {
            positions[token] = index
        }
        return self.connections.values.sorted { first, second in
            let firstPosition = positions[first.subscriptionID] ?? Int.max
            let secondPosition = positions[second.subscriptionID] ?? Int.max
            if firstPosition != secondPosition {
                return firstPosition < secondPosition
            }
            return (first.connection.name, first.id.uuidString) < (
                second.connection.name, second.id.uuidString
            )
        }
    }

    var providers: [ProviderUsage] {
        let instant = self.currentDate
        let states = self.connections.values
        var result: [ProviderUsage] = []
        for token in self.subscriptionLayout.visibleKnownIDs {
            if let state = states.first(where: { $0.subscriptionID == token }) {
                if state.isVisible {
                    result.append(self.providerUsage(for: state, instant: instant))
                }
            } else if let id = QuotaSubscriptionID(token: token) {
                result.append(
                    ProviderUsage(
                        id: token,
                        name: id.label,
                        plan: nil,
                        status: "Connection required",
                        checksEnabled: false,
                        windows: [],
                        subscriptionID: token
                    )
                )
            }
        }
        let ephemeralCandidates = states.filter { state in
            QuotaSubscriptionID(token: state.subscriptionID)?.isPersistent != true
                && state.isVisible
        }
        let ephemeral = ephemeralCandidates.sorted { first, second in
            (first.connection.name, first.id.uuidString) < (
                second.connection.name, second.id.uuidString
            )
        }
        let ephemeralUsage = ephemeral.map { state in
            self.providerUsage(for: state, instant: instant)
        }
        result.append(contentsOf: ephemeralUsage)
        return result
    }

    var subscriptionSettingsEntries: [QuotaSubscriptionSettingsEntry] {
        self.subscriptionLayout.knownIDs.enumerated().map { index, token in
            let state = self.connections.values.first { $0.subscriptionID == token }
            return QuotaSubscriptionSettingsEntry(
                id: token,
                name: state?.connection.name ?? QuotaSubscriptionID(token: token)?.label
                    ?? "Subscription",
                localLabel: "Subscription \(index + 1)",
                isHidden: self.subscriptionLayout.isHidden(token),
                isConnected: state != nil
            )
        }
    }

    var allSubscriptionsHidden: Bool {
        let entries = self.subscriptionSettingsEntries
        let ephemeralStates = self.connections.values.filter { state in
            QuotaSubscriptionID(token: state.subscriptionID)?.isPersistent != true
        }
        let visibleEphemeral = ephemeralStates.contains(where: \.isVisible)
        let hasAny = !entries.isEmpty || !ephemeralStates.isEmpty
        let visiblePersistent = entries.contains { !$0.isHidden }
        return hasAny && !visiblePersistent && !visibleEphemeral
    }

    private func providerUsage(
        for state: QuotaConnectionState,
        instant: Date
    ) -> ProviderUsage {
        let windows =
            state.isEnabled
            ? state.windows.map { window in
                window.presentation(now: instant, calendar: .current, locale: .current)
            }
            : []
        let updated = state.lastSuccessfulCheck.map { date in
            "Last successful check \(date.formatted(date: .abbreviated, time: .shortened))"
        }
        let status = [state.statusText, updated].compactMap(\.self).joined(separator: " · ")
        return ProviderUsage(
            id: state.id.uuidString,
            name: state.connection.name,
            plan: state.plan,
            status: status,
            checksEnabled: state.isEnabled && state.canEnable,
            windows: windows,
            subscriptionID: state.subscriptionID
        )
    }
}

extension QuotaCoordinator {
    func completed(_ id: UUID, token: UUID, result: Result<QuotaReading, QuotaFailure>) {
        guard let attempt = self.attemptState(for: id), attempt.id == token else {
            return
        }
        self.removeAttempt(id)
        let state = attempt.completing(
            result: result,
            current: self.connections[id],
            now: self.currentDate
        )
        if state.map({ !$0.canEnable }) == true {
            self.cancelTargetedSetup(id)
            self.removePreference(id)
        }
        if let state {
            self.setConnection(state, id: id)
        }
        if attempt.queued || self.connections[id]?.needsResetCheck == true {
            self.followUp(id)
        }
    }

    func timedOut(_ id: UUID, token: UUID) {
        guard var attempt = self.attemptState(for: id) else {
            return
        }
        let policy = attempt.policy
        guard
            let state = attempt.timingOut(
                self.connections[id],
                token: token,
                now: self.currentDate,
                policy: policy
            )
        else {
            return
        }
        self.setAttempt(attempt, for: id)
        self.setConnection(state, id: id)
    }
}
