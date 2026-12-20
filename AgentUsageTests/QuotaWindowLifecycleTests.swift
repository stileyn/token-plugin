import Foundation
import Testing

struct QuotaWindowLifecycleTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test
    func resetClearsOnlyExpiredNumbersAndRejectsAPreResetLaunch() throws {
        var state = try self.state()
        let reset = self.start.addingTimeInterval(100)
        let short = try self.window("short", used: 99.9, blocked: true, reset: reset)
        let long = try self.window(
            "long",
            used: 25,
            blocked: false,
            reset: reset.addingTimeInterval(100)
        )
        try state.accept(
            self.reading(state, windows: [short, long], complete: true, at: self.start),
            startedAt: self.start,
            now: self.start,
            policy: .standard
        )
        state.expire(at: reset.addingTimeInterval(-0.1))
        #expect(state.windows[0].usedPercent == 99.9)
        state.expire(at: reset)
        #expect(state.windows[0].pendingCutoff == reset)
        #expect(state.windows[0].usedPercent == nil)
        #expect(!state.windows[0].isBlocked)
        #expect(state.windows[1].usedPercent == 25)
        let after = reset.addingTimeInterval(1)
        let next = try self.window(
            "short",
            used: 5,
            blocked: false,
            reset: reset.addingTimeInterval(100)
        )
        try state.accept(
            self.reading(state, windows: [next, long], complete: true, at: after),
            startedAt: reset.addingTimeInterval(-1),
            now: after,
            policy: .standard
        )
        #expect(state.windows[0].pendingCutoff == reset)
        #expect(state.windows[0].usedPercent == nil)
        let view = state.windows[0].presentation(
            now: after,
            calendar: try LocalUsageFixtures.calendar(),
            locale: Locale(identifier: "en_US")
        )
        #expect(view.status == .awaitingRefresh)
        #expect(view.usedRatio == nil)
        #expect(view.resetText == "Awaiting refresh")
    }

    @Test
    func partialOmissionKeepsPendingAndCompletePostResetAbsenceRemovesIt() throws {
        var state = try self.state()
        let reset = self.start.addingTimeInterval(1)
        let short = try self.window("short", used: 0, blocked: false, reset: reset)
        try state.accept(
            self.reading(state, windows: [short], complete: true, at: self.start),
            startedAt: self.start,
            now: self.start,
            policy: .standard
        )
        let after = reset.addingTimeInterval(1)
        try state.accept(
            self.reading(state, windows: [], complete: false, at: after),
            startedAt: after,
            now: after,
            policy: .standard
        )
        #expect(state.windows.count == 1)
        #expect(state.windows[0].pendingCutoff == reset)
        state.fail(.offline, now: after, policy: .standard)
        #expect(state.windows[0].usedPercent == nil)
        #expect(state.windows[0].pendingCutoff == reset)
        try state.accept(
            self.reading(state, windows: [], complete: true, at: after),
            startedAt: after,
            now: after,
            policy: .standard
        )
        #expect(state.windows.isEmpty)
    }

    @Test
    func failurePreservesStaleBlockAndDeadlineAwarePresentationCannotShowExpiredData() throws {
        var state = try self.state()
        let reset = self.start.addingTimeInterval(100)
        let window = try self.window("short", used: 0.1, blocked: true, reset: reset)
        try state.accept(
            self.reading(state, windows: [window], complete: true, at: self.start),
            startedAt: self.start,
            now: self.start,
            policy: .standard
        )
        state.fail(.timedOut, now: self.start.addingTimeInterval(1), policy: .standard)
        let calendar = try LocalUsageFixtures.calendar()
        let locale = Locale(identifier: "en_US")
        let stale = state.windows[0].presentation(
            now: self.start,
            calendar: calendar,
            locale: locale
        )
        #expect(stale.usedText == "<1%")
        #expect(stale.statusText == "Stale · Exhausted")
        #expect(stale.accessibilityDescription.contains("stale reading"))
        let expired = state.windows[0].presentation(now: reset, calendar: calendar, locale: locale)
        #expect(expired.usedPercent == nil)
        #expect(!expired.isBlocked)
        #expect(expired.status == .awaitingRefresh)
        #expect(!expired.accessibilityDescription.contains("exhausted"))
    }

    @Test
    func partialWindowAccumulationIsBoundedAndRejectedAtomically() throws {
        var state = try self.state()
        let policy = QuotaRefreshPolicy(
            refreshInterval: .seconds(60),
            timeout: .seconds(15),
            retryDelay: .seconds(30),
            presentationInterval: .seconds(1),
            maximumWindows: 1
        )
        let first = try self.window("first", used: 1, blocked: false, reset: nil)
        let second = try self.window("second", used: 2, blocked: false, reset: nil)
        try state.accept(
            self.reading(state, windows: [first], complete: true, at: self.start),
            startedAt: self.start,
            now: self.start,
            policy: policy
        )
        #expect(throws: QuotaFailure.invalidResponse) {
            try state.accept(
                self.reading(state, windows: [second], complete: false, at: self.start),
                startedAt: self.start,
                now: self.start,
                policy: policy
            )
        }
        #expect(state.windows.map(\.id) == ["first"])
        #expect(state.windows[0].usedPercent == 1)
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

    private func window(
        _ id: String,
        used: Double?,
        blocked: Bool,
        reset: Date?
    ) throws -> QuotaReadingWindow {
        try QuotaReadingWindow(
            id: id,
            name: id,
            usedPercent: used,
            isBlocked: blocked,
            resetAt: reset,
            resetRule: "Reset time unavailable"
        )
    }

    private func reading(
        _ state: QuotaConnectionState,
        windows: [QuotaReadingWindow],
        complete: Bool,
        at observed: Date
    ) throws -> QuotaReading {
        QuotaReading(
            identity: try #require(state.connection.expectedIdentity),
            plan: nil,
            windows: windows,
            observedAt: observed,
            isComplete: complete
        )
    }
}
