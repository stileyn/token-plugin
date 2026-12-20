import Foundation

private struct CommandCodeQuotaAccount: Decodable {
    struct Entity: Decodable { let id: String }

    let success: Bool
    let user: Entity
    let org: Entity
}

private struct CommandCodeQuotaMeter: Decodable {
    private enum CodingKeys: String, CodingKey {
        case consumed = "used"
        case allowance = "cap"
        case blocked = "exceeded"
        case deadline = "resetAt"
    }

    let used: Double?
    let cap: Double?
    let isBlocked: Bool
    let resetAt: CommandCodeQuotaDate?

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.used = try? values.decode(Double.self, forKey: .consumed)
        self.cap = try? values.decode(Double.self, forKey: .allowance)
        self.isBlocked = (try? values.decode(Bool.self, forKey: .blocked)) ?? false
        self.resetAt = try values.decodeIfPresent(CommandCodeQuotaDate.self, forKey: .deadline)
    }

    init(used: Double?, cap: Double?, isBlocked: Bool, resetAt: CommandCodeQuotaDate?) {
        self.used = used
        self.cap = cap
        self.isBlocked = isBlocked
        self.resetAt = resetAt
    }

    func window(id: String, name: String, rule: String) throws -> QuotaReadingWindow {
        let percent: Double?
        if let used, let cap, used.isFinite, used >= 0, cap.isFinite, cap > 0 {
            percent = try? QuotaValues.percent(used / cap, unit: .fraction)
        } else {
            percent = nil
        }
        return try QuotaReadingWindow(
            id: id,
            name: name,
            usedPercent: percent,
            isBlocked: self.isBlocked,
            resetAt: self.resetAt?.value,
            resetRule: rule
        )
    }
}

private struct CommandCodeQuotaWindows: Decodable {
    private enum CodingKeys: String, CodingKey {
        case bounded = "limited"
        case session = "fiveHour"
        case week = "weekly"
    }

    let limited: Bool
    let fiveHour: CommandCodeQuotaMeter?
    let weekly: CommandCodeQuotaMeter?
    let hasEntries: Bool

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.limited = try values.decode(Bool.self, forKey: .bounded)
        self.fiveHour = try? values.decode(CommandCodeQuotaMeter.self, forKey: .session)
        self.weekly = try? values.decode(CommandCodeQuotaMeter.self, forKey: .week)
        self.hasEntries = try [CodingKeys.session, .week].contains { key in
            guard values.contains(key) else {
                return false
            }
            return try !values.decodeNil(forKey: key)
        }
    }
}

private struct CommandCodeQuotaCredits: Decodable {
    private enum CodingKeys: String, CodingKey {
        case windows = "windowLimits"
        case accepted = "success"
    }

    let windowLimits: CommandCodeQuotaWindows?

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if values.contains(.accepted), (try? values.decode(Bool.self, forKey: .accepted)) != true {
            self.windowLimits = nil
        } else {
            self.windowLimits = try? values.decode(CommandCodeQuotaWindows.self, forKey: .windows)
        }
    }
}

private struct CommandCodeQuotaSubscription: Decodable {
    struct Plan: Decodable {
        let planId: String?
        let status: String
        let currentPeriodStart: CommandCodeQuotaDate?
        let currentPeriodEnd: CommandCodeQuotaDate?
    }

    private enum CodingKeys: String, CodingKey {
        case result = "data"
        case accepted = "success"
    }

    let data: Plan?

    var label: String? {
        guard let data else {
            return nil
        }
        if data.status == "past_due" {
            return "Payment overdue"
        }
        guard data.status == "active" else {
            return nil
        }
        switch data.planId {
        case "individual-go", "individual-go-v1":
            return "Command Code Go · Provider API unavailable"

        case "individual-goat":
            return "GOAT"

        case "individual-pro", "individual-pro-v1":
            return "Pro"

        case "individual-max":
            return "Max"

        case "teams-pro":
            return "Team"

        default:
            return nil
        }
    }

    var hasMonthlyAllowance: Bool {
        self.data?.status == "active" && self.label != nil && !self.isGo
    }
    var isGo: Bool {
        self.data?.status == "active"
            && ["individual-go", "individual-go-v1"].contains(self.data?.planId)
    }

    var resetAt: Date? {
        guard self.hasMonthlyAllowance,
            let end = self.data?.currentPeriodEnd?.value
        else {
            return nil
        }
        if let start = self.data?.currentPeriodStart?.value, start >= end {
            return nil
        }
        return end
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard values.contains(.result),
            try !values.contains(.accepted) || values.decode(Bool.self, forKey: .accepted)
        else { throw QuotaFailure.invalidResponse }
        self.data = try values.decodeIfPresent(Plan.self, forKey: .result)
    }

    func isCurrent(at now: Date) -> Bool {
        guard self.hasMonthlyAllowance || self.isGo else {
            return false
        }
        if let start = self.data?.currentPeriodStart?.value, start > now {
            return false
        }
        if let end = self.data?.currentPeriodEnd?.value, end <= now {
            return false
        }
        guard let start = self.data?.currentPeriodStart?.value,
            let end = self.data?.currentPeriodEnd?.value
        else {
            return true
        }
        return start < end
    }
}

enum CommandCodeQuotaProtocol {
    static let supportedVersion = "1.100.1"

    static func account(_ data: Data) throws -> QuotaIdentity {
        guard let account = try? JSONDecoder().decode(CommandCodeQuotaAccount.self, from: data),
            account.success
        else {
            throw QuotaFailure.authenticationRequired
        }
        return try QuotaIdentity(
            providerID: "commandcode",
            accountID: account.user.id,
            workspaceID: account.org.id
        )
    }

    static func reading(
        credits: Data,
        subscription: Data?,
        identity: QuotaIdentity,
        observedAt: Date,
        maximumWindows: Int
    ) throws -> QuotaReading {
        let response = try? JSONDecoder().decode(CommandCodeQuotaCredits.self, from: credits)
        let membership = subscription.flatMap { payload in
            try? JSONDecoder().decode(CommandCodeQuotaSubscription.self, from: payload)
        }
        let eligible = membership?.isCurrent(at: observedAt) == true
        let hasEvidence =
            response?.windowLimits != nil || eligible || membership?.data?.status == "past_due"
        guard hasEvidence else { throw QuotaFailure.invalidResponse }
        let current = eligible && membership?.hasMonthlyAllowance == true
        var windows: [QuotaReadingWindow] = []
        let limits = response?.windowLimits
        let bounded = limits?.limited == true
        let confirmedGo =
            membership?.isGo == true && eligible
            && limits?.limited == false && limits?.hasEntries == false
        if current || limits?.limited == true {
            let empty = CommandCodeQuotaMeter(used: nil, cap: nil, isBlocked: false, resetAt: nil)
            let definitions = [
                (
                    "fiveHour", "Session (5h)", "5-hour window; reset time unavailable",
                    limits?.fiveHour
                ),
                ("weekly", "Weekly", "7-day window; reset time unavailable", limits?.weekly),
            ]
            for (id, name, rule, meter) in definitions {
                windows.append(
                    try (bounded ? meter ?? empty : empty).window(id: id, name: name, rule: rule)
                )
            }
            windows.append(
                try QuotaReadingWindow(
                    id: "monthly",
                    name: "Monthly",
                    usedPercent: nil,
                    isBlocked: false,
                    resetAt: current ? membership?.resetAt : nil,
                    resetRule: "Billing cycle; check Studio"
                )
            )
        }
        let reading = QuotaReading(
            identity: identity,
            plan: current || confirmedGo || membership?.data?.status == "past_due"
                ? membership?.label : nil,
            windows: windows,
            observedAt: observedAt,
            isComplete: confirmedGo
        )
        try reading.validate(maximumWindows: maximumWindows, now: observedAt)
        return reading
    }
}
