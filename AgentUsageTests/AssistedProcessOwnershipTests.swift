import XCTest

private final class AssistedTerminationState {
    var terminated = false
}

final class AssistedProcessOwnershipTests: XCTestCase {
    private let expected = URL(fileURLWithPath: "/tmp/AgentUsage.app")
    private let launchDate = Date(timeIntervalSince1970: 100)

    private func process(
        pid: Int32,
        url: URL,
        launchDate: Date?,
        state: AssistedTerminationState
    ) -> AssistedProcessReference {
        let identity = NSObject()
        return AssistedProcessReference(
            processIdentifier: pid,
            bundleURL: url,
            launchDate: launchDate,
            identity: identity,
            terminated: { state.terminated },
            sameInstance: { first, second in first === second }
        )
    }

    func testPositiveCaseUsesInstanceIdentityWithoutLaunchDates() {
        var ownership = AssistedProcessOwnership(expectedBundleURL: self.expected)
        let original = self.process(
            pid: 10,
            url: self.expected,
            launchDate: nil,
            state: AssistedTerminationState()
        )
        XCTAssertTrue(ownership.bind([original]))
        XCTAssertTrue(ownership.validate([original]))
        XCTAssertIdentical(ownership.retained, original)
    }

    func testPreExistingCopyAtAnotherURLCannotBind() {
        var ownership = AssistedProcessOwnership(expectedBundleURL: self.expected)
        let other = self.process(
            pid: 11,
            url: URL(fileURLWithPath: "/tmp/Other.app"),
            launchDate: self.launchDate,
            state: AssistedTerminationState()
        )
        XCTAssertFalse(ownership.bind([other]))
        XCTAssertNil(ownership.retained)
        let original = self.process(
            pid: 10,
            url: self.expected,
            launchDate: self.launchDate,
            state: AssistedTerminationState()
        )
        XCTAssertTrue(ownership.bind([original]))
        XCTAssertFalse(ownership.bind([original]))
    }

    func testAmbiguityPermanentlyStopsAllLaterActions() {
        var ownership = AssistedProcessOwnership(expectedBundleURL: self.expected)
        let original = self.process(
            pid: 10,
            url: self.expected,
            launchDate: nil,
            state: AssistedTerminationState()
        )
        let other = self.process(
            pid: 11,
            url: URL(fileURLWithPath: "/tmp/Other.app"),
            launchDate: nil,
            state: AssistedTerminationState()
        )
        XCTAssertTrue(ownership.bind([original]))
        XCTAssertTrue(ownership.validate([original]))
        XCTAssertFalse(ownership.validate([original, other]))
        var inputs = 0
        var relaunches = 0
        var terminations = 0
        func attempt(_ action: inout Int) {
            guard ownership.validate([original]) else {
                return
            }
            action += 1
        }

        attempt(&inputs)
        attempt(&relaunches)
        attempt(&terminations)

        XCTAssertTrue(ownership.isInvalidated)
        XCTAssertFalse(ownership.validate([original]))
        XCTAssertEqual(inputs, 0)
        XCTAssertEqual(relaunches, 0)
        XCTAssertEqual(terminations, 0)
    }

    func testReplacementAndPIDReuseWithMissingDatesAreRejected() {
        var ownership = AssistedProcessOwnership(expectedBundleURL: self.expected)
        let original = self.process(
            pid: 10,
            url: self.expected,
            launchDate: nil,
            state: AssistedTerminationState()
        )
        XCTAssertTrue(ownership.bind([original]))
        let reusedPID = self.process(
            pid: 10,
            url: self.expected,
            launchDate: nil,
            state: AssistedTerminationState()
        )

        XCTAssertFalse(ownership.validate([reusedPID]))
        XCTAssertTrue(ownership.isInvalidated)
    }

    func testTerminationAndCancellationCloseOwnership() {
        var ownership = AssistedProcessOwnership(expectedBundleURL: self.expected)
        let state = AssistedTerminationState()
        let original = self.process(
            pid: 10,
            url: self.expected,
            launchDate: self.launchDate,
            state: state
        )
        XCTAssertTrue(ownership.bind([original]))
        state.terminated = true
        XCTAssertFalse(ownership.validate([original]))

        var cancelled = AssistedProcessOwnership(expectedBundleURL: self.expected)
        let candidate = self.process(
            pid: 12,
            url: self.expected,
            launchDate: self.launchDate,
            state: AssistedTerminationState()
        )
        XCTAssertTrue(cancelled.bind([candidate]))
        cancelled.cancel()
        XCTAssertFalse(cancelled.validate([candidate]))
        XCTAssertFalse(cancelled.validate([]))
    }
}
