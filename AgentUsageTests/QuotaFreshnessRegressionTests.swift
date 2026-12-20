import Foundation
import Testing

struct QuotaFreshnessRegressionTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test
    func planChangePreservesClearedPendingBoundariesForReportedAndOmittedWindows() throws {
        for supplied in [false, true] {
            var state = try self.state()
            let identity = try #require(state.connection.expectedIdentity)
            let reset = self.start.addingTimeInterval(1)
            let initialWindow = try QuotaReadingWindow(
                id: "week",
                name: "Weekly",
                usedPercent: 99,
                isBlocked: true,
                resetAt: reset,
                resetRule: "Weekly"
            )
            let initial = QuotaReading(
                identity: identity,
                plan: "First",
                windows: [initialWindow],
                observedAt: self.start,
                isComplete: true
            )
            try state.accept(initial, startedAt: self.start, now: self.start, policy: .standard)
            let after = reset.addingTimeInterval(1)
            let nextWindow = try QuotaReadingWindow(
                id: "week",
                name: "Weekly",
                usedPercent: 89,
                isBlocked: true,
                resetAt: after.addingTimeInterval(100),
                resetRule: "Weekly"
            )
            let changed = QuotaReading(
                identity: identity,
                plan: "Second",
                windows: supplied ? [nextWindow] : [],
                observedAt: after,
                isComplete: false
            )
            try state.accept(changed, startedAt: self.start, now: after, policy: .standard)
            #expect(state.windows.first?.pendingCutoff == reset)
            #expect(state.windows.first?.usedPercent == nil)
            #expect(state.windows.first?.isBlocked == false)
        }
    }

    @Test
    func olderObservationCannotReplaceConfirmedDataAndEqualObservationIsValid() throws {
        var state = try self.state()
        let identity = try #require(state.connection.expectedIdentity)
        let freshDate = self.start.addingTimeInterval(10)
        let freshWindow = try QuotaReadingWindow(
            id: "week",
            name: "Weekly",
            usedPercent: 2,
            isBlocked: false,
            resetAt: freshDate.addingTimeInterval(100),
            resetRule: "Weekly"
        )
        let fresh = QuotaReading(
            identity: identity,
            plan: nil,
            windows: [freshWindow],
            observedAt: freshDate,
            isComplete: true
        )
        try state.accept(fresh, startedAt: freshDate, now: freshDate, policy: .standard)
        let oldWindow = try QuotaReadingWindow(
            id: "week",
            name: "Weekly",
            usedPercent: 89,
            isBlocked: true,
            resetAt: nil,
            resetRule: "Weekly"
        )
        let older = QuotaReading(
            identity: identity,
            plan: nil,
            windows: [oldWindow],
            observedAt: self.start,
            isComplete: true
        )
        #expect(throws: QuotaFailure.invalidResponse) {
            try state.accept(older, startedAt: freshDate, now: freshDate, policy: .standard)
        }
        #expect(state.windows.first?.usedPercent == 2)
        #expect(state.lastSuccess == freshDate)
        try state.accept(fresh, startedAt: freshDate, now: freshDate, policy: .standard)
        #expect(state.windows.first?.usedPercent == 2)
    }

    private func state() throws -> QuotaConnectionState {
        let identity = try QuotaIdentity(
            providerID: "synthetic",
            accountID: "first",
            workspaceID: nil
        )
        let connection = QuotaConnection(
            id: UUID(),
            name: "Synthetic",
            disclosure: "Synthetic only",
            fallback: "Provider usage",
            expectedIdentity: identity,
            verifiedIdentity: identity,
            clientBinding: nil
        )
        return QuotaConnectionState(connection: connection, isEnabled: true)
    }
}
