import Foundation

private struct KimiQuotaMeter: Decodable {
    private enum CodingKeys: String, CodingKey {
        case ratio = "used_ratio"
        case deadline = "reset_time"
    }

    let ratio: Double?
    let deadline: String?

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.deadline = try values.decodeIfPresent(String.self, forKey: .deadline)
        if let numeric = try? values.decode(Double.self, forKey: .ratio) {
            self.ratio = numeric
        } else if let string = try? values.decode(String.self, forKey: .ratio) {
            guard let numeric = Double(string), numeric.isFinite else {
                throw QuotaFailure.invalidResponse
            }
            self.ratio = numeric
        } else if try !values.contains(.ratio) || values.decodeNil(forKey: .ratio) {
            self.ratio = nil
        } else {
            throw QuotaFailure.invalidResponse
        }
    }
}

private struct KimiQuotaPayload: Decodable {
    private enum CodingKeys: String, CodingKey {
        case windowValues = "usages"
    }

    private enum WindowKeys: String, CodingKey {
        case session = "limit_5h"
        case weekly = "limit_7d"
        case monthly = "limit_month_total"
        case code = "limit_month_code"
    }

    let usages: [String: KimiQuotaMeter]

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let values = try container.nestedContainer(keyedBy: WindowKeys.self, forKey: .windowValues)
        var known: [String: KimiQuotaMeter] = [:]
        for key in [WindowKeys.session, .weekly, .monthly, .code] where values.contains(key) {
            known[key.rawValue] = try values.decode(KimiQuotaMeter.self, forKey: key)
        }
        self.usages = known
    }
}

enum KimiQuotaProtocol {
    static let supportedVersion = "2.10.1"

    static func reading(
        _ data: Data,
        before: KimiQuotaAccount,
        after: KimiQuotaAccount,
        observedAt: Date,
        maximumWindows: Int
    ) throws -> QuotaReading {
        guard before.identity == after.identity else { throw QuotaFailure.authenticationRequired }
        guard before.plan == after.plan else {
            throw before.plan != nil && after.plan != nil
                ? QuotaFailure.planChanged : QuotaFailure.invalidResponse
        }
        guard let payload = try? JSONDecoder().decode(KimiQuotaPayload.self, from: data) else {
            throw QuotaFailure.invalidResponse
        }
        let definitions = [
            ("limit_5h", "Session (5h)", "5-hour window; reset time unavailable"),
            ("limit_7d", "Weekly", "7-day window; reset time unavailable"),
            ("limit_month_total", "Monthly", "Membership month; reset time unavailable"),
        ]
        var windows: [QuotaReadingWindow] = []
        for (key, name, rule) in definitions {
            guard let meter = payload.usages[key] else { continue }
            var window = try QuotaReadingWindow(
                id: key,
                name: name,
                usedPercent: QuotaValues.percent(meter.ratio, unit: .fraction),
                isBlocked: false,
                resetAt: QuotaAPIDate.decode(meter.deadline),
                resetRule: rule
            )
            if key == "limit_month_total" { window.detail = try Self.codeShare(payload) }
            windows.append(window)
        }
        let complete =
            windows.count == definitions.count && windows.allSatisfy { $0.usedPercent != nil }
        let reading = QuotaReading(
            identity: before.identity,
            plan: after.plan,
            windows: windows,
            observedAt: observedAt,
            isComplete: complete
        )
        try reading.validate(maximumWindows: maximumWindows, now: observedAt)
        return reading
    }

    private static func codeShare(_ payload: KimiQuotaPayload) throws -> String? {
        guard let ratio = payload.usages["limit_month_code"]?.ratio,
            let percent = try QuotaValues.percent(ratio, unit: .fraction)
        else { return nil }
        return "Code share: " + percent.formatted(.number.precision(.fractionLength(0...1))) + "%"
    }
}
