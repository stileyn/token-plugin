import Foundation

extension QuotaCoordinator {
    var isRefreshing: Bool { self.attempts.values.contains(where: \.isValid) }
    var currentDate: Date { self.now() }
    var setup: QuotaSetupPresentation { self.client.presentation }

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

    var accountPeriods: AccountPeriodSnapshots {
        let states = self.connections.values
        if states.contains(where: { $0.isVisible && $0.canEnable && $0.isReportsEnabled }) {
            return .unavailable(
                "Account reports are enabled, but report collection is unavailable in this build. "
                    + "No account history was requested."
            )
        }
        if states.contains(where: { !$0.isVisible && $0.canEnable && $0.isReportsEnabled }) {
            return .unavailable(
                "Account reports are paused for hidden subscriptions. "
                    + "No account history was requested."
            )
        }
        return .empty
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

    @discardableResult
    func setReportsEnabled(_ enabled: Bool, id: UUID) -> Bool {
        guard let state = self.connections[id], !enabled || state.canEnable,
            (try? self.preferences.saveReports(enabled, for: state.connection)) != nil
        else { return false }
        if self.connections[id]?.isReportsEnabled != enabled {
            self.setConnectionReportsEnabled(enabled, id: id)
        }
        return true
    }

    func shutdown() {
        self.panelClosed()
        self.client.cancel()
        self.client.cancelTasks()
        for id in self.attempts.keys {
            self.attempts[id]?.retire(clearQueue: true)
        }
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
