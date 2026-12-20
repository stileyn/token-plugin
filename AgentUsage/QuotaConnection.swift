import Foundation

enum QuotaBinding: Equatable, Sendable {
    case client(QuotaCLIBinding)
    case api(QuotaAPIBinding)

    var client: QuotaCLIBinding? {
        guard case .client(let binding) = self else {
            return nil
        }
        return binding
    }
    var api: QuotaAPIBinding? {
        guard case .api(let binding) = self else {
            return nil
        }
        return binding
    }
    var providerID: String {
        switch self {
        case .client(let binding):
            binding.kind == .codex ? "codex" : "opencode-go"

        case .api(let binding):
            binding.kind == .commandCode ? "commandcode" : "kimi"
        }
    }
    var kind: QuotaSetupKind {
        switch self {
        case .client(let binding):
            .client(binding.kind)

        case .api(let binding):
            .api(binding.kind)
        }
    }
    var name: String {
        switch self {
        case .client(let binding):
            binding.kind.providerName

        case .api(let binding):
            binding.kind.displayName
        }
    }
    var disclosure: String {
        switch self {
        case .client(let binding):
            binding.kind.disclosure

        case .api(let binding):
            binding.kind.disclosure
        }
    }
    var fallback: String {
        self.api?.kind.fallback ?? """
            Open the client's usage view when automatic limits are unavailable.
            Reconnect after client or account changes.
            """
    }
}

struct QuotaConnection: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let disclosure: String
    let fallback: String
    let expectedIdentity: QuotaIdentity?
    let verifiedIdentity: QuotaIdentity?
    let binding: QuotaBinding?

    var clientBinding: QuotaCLIBinding? { self.binding?.client }
    var apiBinding: QuotaAPIBinding? { self.binding?.api }

    var isVerified: Bool {
        self.expectedIdentity != nil && self.expectedIdentity == self.verifiedIdentity
            && (self.binding.map { $0.providerID == self.expectedIdentity?.providerID } ?? true)
    }
}
