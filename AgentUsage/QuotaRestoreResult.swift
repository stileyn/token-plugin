import Foundation

enum QuotaRestoreResult {
    case inserted
    case retained
    case invalidated
    case retired
}

@MainActor
func restoreQuotaConnection(
    _ connection: QuotaConnection,
    into connections: inout [UUID: QuotaConnectionState],
    retired: Set<UUID>,
    preferences: QuotaConsentPreferences,
    invalidate: @MainActor () -> Void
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
            invalidate()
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
func unpinSavedKey(_ entry: QuotaSavedKey, from connections: inout [UUID: QuotaConnectionState]) {
    for id in connections.keys where connections[id]?.savedKey?.hasSameItem(as: entry) == true {
        connections[id]?.savedKey = nil
    }
}
