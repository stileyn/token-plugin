import Foundation

enum QuotaSecretFailure: Error, Equatable, Sendable {
    case unavailable
    case duplicate
    case notFound
    case cancelled

    var message: String {
        switch self {
        case .unavailable:
            "Saved-key storage unavailable. Continue in memory."

        case .duplicate:
            "Saved item already exists. It was not overwritten."

        case .notFound:
            "Saved key not found. Enter a key to reconnect."

        case .cancelled:
            "Save cancelled"
        }
    }
}

struct QuotaSavedKey: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let kind: QuotaAPIKind
    let creation: UUID
    var cleanupOnly: Bool

    var cleanupIntent: Self {
        var result = self
        result.cleanupOnly = true
        return result
    }

    func hasSameItem(as other: Self) -> Bool {
        self.id == other.id && self.kind == other.kind && self.creation == other.creation
    }
}

struct QuotaSecretStore: Sendable {
    let save: @Sendable (QuotaAPIKey, QuotaSavedKey) async throws -> Void
    let read: @Sendable (QuotaSavedKey) async throws -> QuotaAPIKey
    let forget: @Sendable (QuotaSavedKey) async throws -> Void
}
