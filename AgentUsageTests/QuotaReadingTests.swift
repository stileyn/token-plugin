import Foundation
import Testing

struct QuotaReadingTests {
    @Test
    func explicitUnitsKeepMissingAndZeroDistinct() throws {
        #expect(try QuotaValues.percent(0.25, unit: .fraction) == 25)
        #expect(try QuotaValues.percent(25, unit: .percent) == 25)
        #expect(try QuotaValues.percent(0, unit: .percent) == 0)
        #expect(try QuotaValues.percent(nil, unit: .fraction) == nil)
        for value in [-1, Double.nan, Double.infinity, 101] {
            #expect(throws: QuotaFailure.invalidResponse) {
                try QuotaValues.percent(value, unit: .percent)
            }
        }
        #expect(throws: QuotaFailure.invalidResponse) {
            try QuotaValues.percent(1.1, unit: .fraction)
        }
    }

    @Test
    func epochUnitsDoNotGuessFromMagnitude() throws {
        let seconds = try QuotaValues.instant(1_800_000_000, unit: .seconds)
        let milliseconds = try QuotaValues.instant(1_800_000_000_000, unit: .milliseconds)
        #expect(seconds == milliseconds)
        #expect(try QuotaValues.instant(1_000, unit: .milliseconds).timeIntervalSince1970 == 1)
        for value in [Double.nan, Double.infinity, Double.greatestFiniteMagnitude] {
            #expect(throws: QuotaFailure.invalidResponse) {
                try QuotaValues.instant(value, unit: .seconds)
            }
        }
    }

    @Test
    func unknownUsageAndExplicitBlockStayIndependentOfRounding() throws {
        let unknown = try QuotaReadingWindow(
            id: "week",
            name: "Weekly",
            usedPercent: nil,
            isBlocked: false,
            resetAt: nil,
            resetRule: "7 days"
        )
        #expect(unknown.usedPercent == nil)
        #expect(!unknown.isBlocked)
        let rounded = try QuotaValues.percent(99.9, unit: .percent)
        let blocked = try QuotaReadingWindow(
            id: "day",
            name: "Session",
            usedPercent: rounded,
            isBlocked: true,
            resetAt: nil,
            resetRule: "5 hours"
        )
        #expect(blocked.usedPercent == 100)
        #expect(blocked.isBlocked)
        #expect(throws: QuotaFailure.invalidResponse) {
            try QuotaReadingWindow(
                id: "",
                name: "",
                usedPercent: 0,
                isBlocked: false,
                resetAt: nil,
                resetRule: ""
            )
        }
    }

    @Test
    func identityRequiresAnExplicitProviderAndAccountScope() throws {
        let first = try QuotaIdentity(providerID: "synthetic", accountID: "first", workspaceID: nil)
        let second = try QuotaIdentity(
            providerID: "synthetic",
            accountID: "first",
            workspaceID: "team"
        )
        #expect(first != second)
        #expect(throws: QuotaFailure.authenticationRequired) {
            try QuotaIdentity(providerID: "synthetic", accountID: "", workspaceID: nil)
        }
        #expect(QuotaFailure.invalidResponse.message == "Invalid limit response")
    }
}
