import Foundation
import Testing

struct QuotaReadingTests {
    @Test
    func explicitUnitsKeepMissingAndZeroDistinct() throws {
        #expect(try QuotaValues.percent(0.25, unit: .fraction) == 25)
        #expect(try QuotaValues.percent(25, unit: .percent) == 25)
        #expect(try QuotaValues.percent(0, unit: .percent) == 0)
        #expect(try QuotaValues.percent(nil, unit: .fraction) == nil)
        for value in [-1, Double.nan, Double.infinity] {
            #expect(throws: QuotaFailure.invalidResponse) {
                try QuotaValues.percent(value, unit: .percent)
            }
        }
        #expect(throws: QuotaFailure.invalidResponse) {
            try QuotaValues.percent(Double.greatestFiniteMagnitude, unit: .fraction)
        }
    }

    @Test
    func explicitOveragePreservesUsageWithoutInferringBlock() throws {
        #expect(try QuotaValues.percent(101, unit: .percent) == 101)
        #expect(try QuotaValues.percent(1.01, unit: .fraction) == 101)
        let window = try QuotaReadingWindow(
            id: "week",
            name: "Weekly",
            usedPercent: 101,
            isBlocked: false,
            resetAt: nil,
            resetRule: "7 days"
        )
        #expect(window.usedPercent == 101)
        #expect(!window.isBlocked)
        for value in [-1, Double.nan, Double.infinity] {
            #expect(throws: QuotaFailure.invalidResponse) {
                try QuotaReadingWindow(
                    id: "week",
                    name: "Weekly",
                    usedPercent: value,
                    isBlocked: false,
                    resetAt: nil,
                    resetRule: "7 days"
                )
            }
        }
    }

    @Test
    func normalizationKeepsPositivePrecisionAtBothEnds() throws {
        let small = try QuotaValues.percent(0.1, unit: .percent)
        let nearFull = try QuotaValues.percent(99.9, unit: .percent)
        #expect(small == 0.1)
        #expect(nearFull == 99.9)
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
        #expect(blocked.usedPercent == 99.9)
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
    func presentationDistinguishesSmallPositiveFullAndBlocked() {
        for (value, text) in [
            (0.0, "0%"), (0.1, "<1%"), (99.9, "<100%"), (100.0, "100%"),
            (100.1, ">100%"), (101.0, "101%"),
        ] {
            let window = QuotaWindow(
                id: "week",
                name: "Weekly",
                usedPercent: value,
                resetText: "7 days",
                resetAccessibility: "Reset time unavailable",
                isBlocked: false,
                status: .current
            )
            #expect(window.usedText == text)
            #expect(window.usedRatio == min(value / 100, 1))
            #expect(
                (window.meterAccessibilityDescription == "0% used, empty meter") == (value == 0)
            )
        }
        let blocked = QuotaWindow(
            id: "week",
            name: "Weekly",
            usedPercent: 0.1,
            resetText: "7 days",
            resetAccessibility: "Reset time unavailable",
            isBlocked: true,
            status: .current
        )
        #expect(blocked.statusText == "Exhausted")
        #expect(blocked.meterAccessibilityDescription == "exhausted, provider blocked")
    }

    @Test
    func publicationRejectsAmbiguousWindowsAndObservationTimes() throws {
        let identity = try QuotaIdentity(
            providerID: "synthetic",
            accountID: "first",
            workspaceID: nil
        )
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let window = try QuotaReadingWindow(
            id: "week",
            name: "Weekly",
            usedPercent: 0.1,
            isBlocked: false,
            resetAt: nil,
            resetRule: "7 days"
        )
        for (windows, observed) in [
            ([window, window], now), ([window], Date(timeIntervalSince1970: .nan)),
            ([window], now.addingTimeInterval(1)),
        ] {
            let reading = QuotaReading(
                identity: identity,
                plan: nil,
                windows: windows,
                observedAt: observed,
                isComplete: true
            )
            #expect(throws: QuotaFailure.invalidResponse) {
                try reading.validate(maximumWindows: 2, now: now)
            }
        }
        #expect(throws: QuotaFailure.authenticationRequired) {
            try QuotaIdentity(providerID: "  ", accountID: "first", workspaceID: nil)
        }
        let opaque = try QuotaIdentity(
            providerID: "synthetic",
            accountID: " first ",
            workspaceID: nil
        )
        #expect(opaque.accountID == " first ")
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
