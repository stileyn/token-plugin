import Foundation

enum QuotaFailure: Error, Equatable, Sendable {
    case offline
    case authenticationRequired
    case rateLimited(retryAt: Date)
    case unsupported
    case invalidResponse
    case timedOut

    var message: String {
        switch self {
        case .offline:
            "Offline"

        case .authenticationRequired:
            "Connection required"

        case .rateLimited:
            "Rate limited"

        case .unsupported:
            "Live limits unavailable"

        case .invalidResponse:
            "Invalid limit response"

        case .timedOut:
            "Limit check timed out"
        }
    }
}

struct QuotaIdentity: Hashable, Sendable {
    let providerID: String
    let accountID: String
    let workspaceID: String?

    init(providerID: String, accountID: String, workspaceID: String?) throws {
        guard !providerID.isEmpty, !accountID.isEmpty, workspaceID?.isEmpty != true else {
            throw QuotaFailure.authenticationRequired
        }
        self.providerID = providerID
        self.accountID = accountID
        self.workspaceID = workspaceID
    }
}

struct QuotaReadingWindow: Equatable, Sendable {
    let id: String
    let name: String
    let usedPercent: Int?
    let isBlocked: Bool
    let resetAt: Date?
    let resetRule: String

    init(
        id: String,
        name: String,
        usedPercent: Int?,
        isBlocked: Bool,
        resetAt: Date?,
        resetRule: String
    ) throws {
        guard !id.isEmpty, !name.isEmpty, !resetRule.isEmpty,
            usedPercent.map({ (0...100).contains($0) }) ?? true,
            resetAt.map({ (Date.distantPast...Date.distantFuture).contains($0) }) ?? true
        else {
            throw QuotaFailure.invalidResponse
        }
        self.id = id
        self.name = name
        self.usedPercent = usedPercent
        self.isBlocked = isBlocked
        self.resetAt = resetAt
        self.resetRule = resetRule
    }
}

struct QuotaReading: Equatable, Sendable {
    let identity: QuotaIdentity
    let plan: String?
    let windows: [QuotaReadingWindow]
    let observedAt: Date
    let isComplete: Bool
}
