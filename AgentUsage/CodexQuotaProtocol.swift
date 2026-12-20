import Foundation

struct CodexQuotaAccount: Equatable, Sendable {
    let identity: QuotaIdentity
    let backendOrigin: String
}

private struct CodexAccountResponse: Decodable {
    struct Account: Decodable { let type: String }
    struct Routing: Decodable {
        let chatgptAccountId: String
        let backendOrigin: String
    }

    let account: Account?
    let userId: String?
    let workspaceRouting: Routing?
}

private struct CodexLimitProof: Decodable {
    private enum CodingKeys: String, CodingKey {
        case accountID = "accountId"
        case permission = "ordinaryUsageAllowed"
    }

    let accountID: String

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.accountID = try values.decode(String.self, forKey: .accountID)
        _ = try values.decode(Bool.self, forKey: .permission)
    }
}

private struct CodexLimitResponse: Decodable {
    struct Window: Decodable {
        let usedPercent: Int32
        let windowDurationMins: Int64?
        let resetsAt: Int64?
    }

    struct Bucket: Decodable {
        let limitId: String?
        let limitName: String?
        let primary: Window?
        let secondary: Window?
        let planType: String?
    }

    private enum CodingKeys: String, CodingKey {
        case legacyLimits = "rateLimits"
        case keyedLimits = "rateLimitsByLimitId"
    }

    let buckets: [String: Bucket]
    let isComplete: Bool

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let map = try values.decodeIfPresent([String: Bucket].self, forKey: .keyedLimits)
        if let map, !map.isEmpty {
            self.buckets = map
            self.isComplete = true
        } else {
            let legacy = try values.decode(Bucket.self, forKey: .legacyLimits)
            guard legacy.primary != nil || legacy.secondary != nil else {
                throw QuotaFailure.invalidResponse
            }
            self.buckets = [legacy.limitId ?? "codex": legacy]
            self.isComplete = false
        }
    }
}

enum CodexQuotaProtocol {
    static let supportedVersion = "0.179.0"
    private static let backendOrigin = "https://chatgpt.com"
    private static let minutesPerWeek: Int64 = 10_080
    private static let sessionMinutes: Int64 = 300
    private static let secondsPerMinute = 60.0

    static func account(_ data: Data) throws -> CodexQuotaAccount {
        guard let response = try? JSONDecoder().decode(CodexAccountResponse.self, from: data),
            response.account?.type == "chatgpt",
            let user = response.userId,
            let routing = response.workspaceRouting,
            routing.backendOrigin == Self.backendOrigin
        else { throw QuotaFailure.authenticationRequired }
        return CodexQuotaAccount(
            identity: try QuotaIdentity(
                providerID: "codex",
                accountID: user,
                workspaceID: routing.chatgptAccountId
            ),
            backendOrigin: routing.backendOrigin
        )
    }

    static func reading(
        _ data: Data,
        before: CodexQuotaAccount,
        after: CodexQuotaAccount,
        observedAt: Date,
        maximumWindows: Int
    ) throws -> QuotaReading {
        guard before == after,
            let proof = try? JSONDecoder().decode(CodexLimitProof.self, from: data),
            proof.accountID == before.identity.workspaceID
        else { throw QuotaFailure.authenticationRequired }
        guard let response = try? JSONDecoder().decode(CodexLimitResponse.self, from: data) else {
            throw QuotaFailure.invalidResponse
        }
        let buckets = response.buckets
        guard buckets.count <= maximumWindows else { throw QuotaFailure.invalidResponse }
        var windows: [QuotaReadingWindow] = []
        for (id, bucket) in buckets.sorted(by: { $0.key < $1.key }) {
            guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                bucket.limitId.map({ $0 == id }) ?? true
            else { throw QuotaFailure.invalidResponse }
            for (slot, window) in [("Primary", bucket.primary), ("Secondary", bucket.secondary)] {
                guard let window else { continue }
                windows.append(try Self.window(window, bucket: bucket, id: id, slot: slot))
            }
        }
        let plans = Set(buckets.values.compactMap(\.planType))
        let reading = QuotaReading(
            identity: before.identity,
            plan: plans.count == 1 ? plans.first : nil,
            windows: windows,
            observedAt: observedAt,
            isComplete: response.isComplete
        )
        try reading.validate(maximumWindows: maximumWindows, now: observedAt)
        return reading
    }

    private static func window(
        _ window: CodexLimitResponse.Window,
        bucket: CodexLimitResponse.Bucket,
        id: String,
        slot: String
    ) throws -> QuotaReadingWindow {
        let timing = try Self.timing(window.windowDurationMins, slot: slot)
        let reset = try window.resetsAt.map { try QuotaValues.instant(Double($0), unit: .seconds) }
        return try QuotaReadingWindow(
            id: id + "/" + slot,
            name: (bucket.limitName ?? id) + " · " + timing.label,
            usedPercent: QuotaValues.percent(Double(window.usedPercent), unit: .percent),
            isBlocked: false,
            resetAt: reset,
            resetRule: timing.rule
        )
    }

    private static func timing(
        _ minutes: Int64?,
        slot: String
    ) throws -> (label: String, rule: String) {
        guard let minutes else {
            return (slot, "Reset time unavailable")
        }
        let seconds = Double(minutes) * Self.secondsPerMinute
        guard minutes > 0, seconds <= Date.distantFuture.timeIntervalSince(.distantPast) else {
            throw QuotaFailure.invalidResponse
        }
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.unitsStyle = .abbreviated
        let duration = formatter.string(from: seconds) ?? "\(minutes) min"
        let label: String
        switch minutes {
        case Self.minutesPerWeek:
            label = "Weekly"

        case Self.sessionMinutes:
            label = "Session (\(duration))"

        default:
            label = "Window (\(duration))"
        }
        return (label, duration + " · Reset time unavailable")
    }
}
