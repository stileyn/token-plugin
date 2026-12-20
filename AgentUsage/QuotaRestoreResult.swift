import Foundation

enum QuotaRestoreResult {
    case inserted
    case retained
    case invalidated
    case retired
}

@MainActor
func restoreConnection(
    _ connection: QuotaConnection,
    _ connections: inout [UUID: QuotaConnectionState],
    _ retired: Set<UUID>,
    _ preferences: QuotaConsentPreferences
) -> QuotaRestoreResult {
    guard !retired.contains(connection.id) else {
        return .retired
    }
    if let existing = connections[connection.id] {
        let changed =
            existing.connection.expectedIdentity != connection.expectedIdentity
            || existing.connection.verifiedIdentity != connection.verifiedIdentity
        if changed {
            connections[connection.id]?.isEnabled = false
            connections[connection.id]?.requiresVerification = true
        }
        return changed ? .invalidated : .retained
    }
    connections[connection.id] = QuotaConnectionState(
        connection: connection,
        isEnabled: preferences.enabled(for: connection)
    )
    return .inserted
}

@MainActor
func restoreInitialConnections(
    _ initial: [(connection: QuotaConnection, isVisible: Bool)],
    _ preferences: QuotaConsentPreferences,
    _ layoutState: QuotaSubscriptionLayoutState
) -> [UUID: QuotaConnectionState] {
    let ordered = initial.sorted { first, second in
        QuotaSubscriptionID.defaultSort(first.connection, second.connection)
    }
    var connections: [UUID: QuotaConnectionState] = [:]
    for entry in ordered {
        let result = restoreConnection(entry.connection, &connections, [], preferences)
        if result == .inserted, let token = connections[entry.connection.id]?.subscriptionID {
            let visible = layoutState.register(token, defaultVisible: entry.isVisible)
            connections[entry.connection.id]?.isVisible = visible
        }
    }
    return connections
}

@MainActor
func unpinSavedKey(_ entry: QuotaSavedKey, from connections: inout [UUID: QuotaConnectionState]) {
    for id in connections.keys where connections[id]?.savedKey?.hasSameItem(as: entry) == true {
        connections[id]?.savedKey = nil
    }
}

extension QuotaSubscriptionLayoutState {
    func restoreManagedConnection(
        _ connection: QuotaConnection,
        _ connections: inout [UUID: QuotaConnectionState],
        _ retired: Set<UUID>,
        _ preferences: QuotaConsentPreferences,
        _ defaultVisible: Bool
    ) -> QuotaRestoreResult {
        let result = restoreConnection(connection, &connections, retired, preferences)
        if result == .inserted, let token = connections[connection.id]?.subscriptionID {
            let visible = self.register(token, defaultVisible: defaultVisible)
            connections[connection.id]?.isVisible = visible
        }
        return result
    }
}

@MainActor
func prepareConnectedQuotaState(
    _ state: QuotaConnectionState,
    layoutState: QuotaSubscriptionLayoutState
) -> QuotaConnectionState {
    var next = state
    let visible = layoutState.register(state.subscriptionID, defaultVisible: true)
    next.isVisible = visible
    if !visible {
        next.generation = UUID()
        next.clear()
    }
    return next
}
