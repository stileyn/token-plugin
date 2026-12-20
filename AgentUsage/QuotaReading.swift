import Foundation

enum QuotaFailure: Error, Equatable, Sendable {
    case offline
    case authenticationRequired
    case rateLimited(retryAt: Date)
    case unsupported
    case invalidResponse
    case planChanged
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

        case .planChanged:
            "Plan changed; check again"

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
        guard !providerID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !accountID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            workspaceID.map({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? true
        else {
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
    let usedPercent: Double?
    let isBlocked: Bool
    let resetAt: Date?
    let resetRule: String
    var detail: String?

    init(
        id: String,
        name: String,
        usedPercent: Double?,
        isBlocked: Bool,
        resetAt: Date?,
        resetRule: String
    ) throws {
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !resetRule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            usedPercent.map({ $0.isFinite && $0 >= 0 }) ?? true,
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

    func validate(maximumWindows: Int, now: Date) throws {
        guard self.windows.count <= maximumWindows,
            Set(self.windows.map(\.id)).count == self.windows.count,
            (Date.distantPast...Date.distantFuture).contains(self.observedAt),
            self.observedAt <= now
        else {
            throw QuotaFailure.invalidResponse
        }
    }
}
