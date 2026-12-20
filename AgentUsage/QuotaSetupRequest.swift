import Foundation

struct QuotaClientSelection: Equatable, Sendable {
    let url: URL
    let kind: QuotaClientKind
}

enum QuotaSetupKind: Equatable, Sendable {
    case client(QuotaClientKind)
    case api(QuotaAPIKind)
}

enum QuotaSetupSource: Equatable, Sendable {
    case client(QuotaClientSelection)
    case api(QuotaAPIKind)
    case saved(QuotaSavedKey)
}

struct QuotaReplacementTarget: Equatable, Sendable {
    enum Availability: Equatable, Sendable {
        case available
        case hidden
        case unavailable
    }

    let id: UUID
    let kind: QuotaSetupKind

    func current(
        in connections: [UUID: QuotaConnectionState],
        expectedKind: QuotaSetupKind
    ) -> QuotaConnectionState? {
        guard self.kind == expectedKind else {
            return nil
        }
        guard let state = connections[self.id], state.connection.binding?.kind == self.kind else {
            return nil
        }
        return state
    }

    func availability(
        in connections: [UUID: QuotaConnectionState],
        expectedKind: QuotaSetupKind,
        layout: QuotaSubscriptionLayout
    ) -> Availability {
        guard let state = self.current(in: connections, expectedKind: expectedKind) else {
            return .unavailable
        }
        return layout.isHidden(state.subscriptionID) ? .hidden : .available
    }
}

enum QuotaSetupRequest: Sendable {
    case client(QuotaClientSelection)
    case api(QuotaAPIBinding)
    case saved(QuotaSavedKey)

    var kind: QuotaSetupKind {
        switch self {
        case .client(let selection):
            .client(selection.kind)

        case .api(let binding):
            .api(binding.kind)

        case .saved(let entry):
            .api(entry.kind)
        }
    }
    var source: QuotaSetupSource {
        switch self {
        case .client(let selection):
            .client(selection)

        case .api(let binding):
            .api(binding.kind)

        case .saved(let entry):
            .saved(entry)
        }
    }
    var keyID: UUID? {
        switch self {
        case .api(let binding):
            binding.key.id

        case .saved(let entry):
            entry.id

        case .client:
            nil
        }
    }

    var subscriptionID: String {
        switch self {
        case .client(let selection):
            QuotaSubscriptionID.client(selection.kind).token

        case .api(let binding):
            QuotaSubscriptionID.api(kind: binding.kind, id: binding.key.id).token

        case .saved(let entry):
            QuotaSubscriptionID.api(kind: entry.kind, id: entry.id).token
        }
    }

    var savedKey: QuotaSavedKey? {
        guard case .saved(let entry) = self else {
            return nil
        }
        return entry
    }

    func permits(replacing: UUID?, connections: [UUID: QuotaConnectionState]) -> Bool {
        if let replacing {
            guard connections[replacing]?.connection.binding?.kind == self.kind else {
                return false
            }
        }
        switch self {
        case .client(let selection):
            let existing = connections.values.first { state in
                state.connection.clientBinding?.kind == selection.kind
            }
            return existing?.id == replacing

        case .api(let binding):
            return !connections.values.contains { state in
                state.connection.apiBinding?.key.id == binding.key.id
            }

        case .saved(let entry):
            return !entry.cleanupOnly
                && !connections.values.contains { $0.connection.apiBinding?.key.id == entry.id }
        }
    }
}
