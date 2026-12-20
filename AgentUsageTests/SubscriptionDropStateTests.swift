import CoreGraphics
import XCTest

@MainActor
final class SubscriptionDropStateTests: XCTestCase {
    private let visibleIDs = ["a", "b", "c"]
    private let frames: [String: CGRect] = [
        "a": CGRect(x: 0, y: 0, width: 100, height: 90),
        "b": CGRect(x: 0, y: 100, width: 100, height: 90),
        "c": CGRect(x: 0, y: 200, width: 100, height: 90),
    ]

    func testAuthenticatedCurrentDragCommitsOnlyOnce() throws {
        let marker = UUID()
        var state = SubscriptionDropState()
        XCTAssertNil(
            state.begin(sourceID: "missing", visibleIDs: self.visibleIDs, marker: marker)
        )
        XCTAssertEqual(
            state.begin(sourceID: "c", visibleIDs: self.visibleIDs, marker: marker),
            marker
        )
        XCTAssertTrue(
            state.canPreview(
                hasConforming: true,
                visibleIDs: self.visibleIDs,
                frames: self.frames
            )
        )
        XCTAssertFalse(
            state.canPreview(
                hasConforming: false,
                visibleIDs: self.visibleIDs,
                frames: self.frames
            )
        )
        XCTAssertEqual(
            state.preview(locationY: 5, visibleIDs: self.visibleIDs, frames: self.frames),
            .before("a")
        )
        XCTAssertEqual(state.dropDestination, .before("a"))
        let request = try XCTUnwrap(
            state.prepareCommit(
                locationY: 5,
                visibleIDs: self.visibleIDs,
                frames: self.frames
            )
        )
        XCTAssertEqual(request.sourceID, "c")
        XCTAssertEqual(request.destination, .before("a"))
        let accepted = state.completeDrop(
            request,
            payload: SubscriptionDropPayload.data(for: marker)
        )
        XCTAssertEqual(accepted?.sourceID, "c")
        XCTAssertEqual(accepted?.destination, .before("a"))
        XCTAssertEqual(state.completion?.sourceID, "c")
        XCTAssertEqual(state.completion?.destination, .before("a"))
        XCTAssertFalse(state.isDragging)
        XCTAssertNil(state.pendingCommit)
        XCTAssertNil(
            state.completeDrop(request, payload: SubscriptionDropPayload.data(for: marker))
        )
    }

    func testMalformedWrongMarkerAndExternalInputRejectWithoutCompletion() throws {
        let marker = UUID()
        let malformedPrepared = try self.preparedState(marker: marker)
        var malformed = malformedPrepared.state
        XCTAssertNil(
            malformed.completeDrop(malformedPrepared.commit, payload: Data("client:codex".utf8))
        )
        XCTAssertNil(malformed.completion)
        XCTAssertFalse(malformed.isDragging)

        let wrongPrepared = try self.preparedState(marker: marker)
        var wrong = wrongPrepared.state
        XCTAssertNil(
            wrong.completeDrop(
                wrongPrepared.commit,
                payload: SubscriptionDropPayload.data(for: UUID())
            )
        )
        XCTAssertNil(wrong.completion)
        XCTAssertFalse(wrong.isDragging)

        var external = SubscriptionDropState()
        XCTAssertNil(
            external.prepareCommit(
                locationY: 5,
                visibleIDs: self.visibleIDs,
                frames: self.frames
            )
        )
        let externalPayload = SubscriptionDropPayload.data(for: UUID())
        XCTAssertNil(
            external.completeDrop(
                SubscriptionDropState.Commit(
                    marker: UUID(),
                    sourceID: "c",
                    destination: .before("a"),
                    visibleIDs: self.visibleIDs,
                    frames: self.frames,
                    revision: 0
                ),
                payload: externalPayload
            )
        )
        XCTAssertNil(external.completion)
    }

    func testOldMarkerAfterRetireAndRestartRejectsStalePayload() throws {
        let oldMarker = UUID()
        let oldPrepared = try self.preparedState(marker: oldMarker)
        var state = oldPrepared.state
        state.retire()
        let newMarker = UUID()
        XCTAssertEqual(
            state.begin(sourceID: "c", visibleIDs: self.visibleIDs, marker: newMarker),
            newMarker
        )
        XCTAssertEqual(
            state.preview(locationY: 5, visibleIDs: self.visibleIDs, frames: self.frames),
            .before("a")
        )
        let commit = try XCTUnwrap(
            state.prepareCommit(
                locationY: 5,
                visibleIDs: self.visibleIDs,
                frames: self.frames
            )
        )
        XCTAssertNil(
            state.completeDrop(commit, payload: SubscriptionDropPayload.data(for: oldMarker))
        )
        XCTAssertNil(state.completion)
        XCTAssertFalse(state.isDragging)
    }

    func testChangedVisibleSequenceRejectsStaleCompletion() throws {
        let marker = UUID()
        let prepared = try self.preparedState(marker: marker)
        var sequence = prepared.state
        XCTAssertFalse(sequence.reconcile(visibleIDs: ["a", "c", "b"]))
        XCTAssertNil(sequence.dropDestination)
        XCTAssertNil(
            sequence.completeDrop(
                prepared.commit,
                payload: SubscriptionDropPayload.data(for: marker)
            )
        )
        XCTAssertNil(sequence.completion)
        XCTAssertFalse(sequence.isDragging)
    }

    func testLostSourceTargetAndCancellationRejectStaleCompletion() throws {
        let sourceMarker = UUID()
        let sourcePrepared = try self.preparedState(marker: sourceMarker)
        var source = sourcePrepared.state
        XCTAssertTrue(source.reconcile(visibleIDs: ["a", "b"]))
        XCTAssertFalse(source.isDragging)
        XCTAssertNil(
            source.completeDrop(
                sourcePrepared.commit, payload: SubscriptionDropPayload.data(for: sourceMarker)
            )
        )

        let targetMarker = UUID()
        let targetPrepared = try self.preparedState(marker: targetMarker)
        var target = targetPrepared.state
        XCTAssertTrue(target.reconcile(visibleIDs: ["b", "c"]))
        XCTAssertFalse(target.isDragging)
        XCTAssertNil(
            target.completeDrop(
                targetPrepared.commit, payload: SubscriptionDropPayload.data(for: targetMarker)
            )
        )

        let cancelledMarker = UUID()
        let cancelledPrepared = try self.preparedState(marker: cancelledMarker)
        var cancelled = cancelledPrepared.state
        cancelled.retire()
        XCTAssertFalse(cancelled.isDragging)
        XCTAssertNil(
            cancelled.completeDrop(
                cancelledPrepared.commit,
                payload: SubscriptionDropPayload.data(for: cancelledMarker)
            )
        )
    }

    func testChangedDestinationRejectsCommitWithoutLosingPreview() {
        let marker = UUID()
        var changed = self.previewedState(marker: marker)
        XCTAssertNil(
            changed.prepareCommit(
                locationY: 300,
                visibleIDs: self.visibleIDs,
                frames: self.frames
            )
        )
        XCTAssertNil(changed.pendingCommit)
        XCTAssertTrue(changed.isDragging)
        XCTAssertEqual(changed.dropDestination, .before("a"))
    }

    func testExitReentryOutsideFinishAndPendingRetirement() throws {
        let marker = UUID()
        var state = SubscriptionDropState()
        XCTAssertNotNil(state.begin(sourceID: "c", visibleIDs: self.visibleIDs, marker: marker))
        XCTAssertEqual(
            state.preview(locationY: 5, visibleIDs: self.visibleIDs, frames: self.frames),
            .before("a")
        )
        state.exited()
        XCTAssertNil(state.dropDestination)
        XCTAssertTrue(state.isDragging)
        XCTAssertEqual(
            state.preview(locationY: 5, visibleIDs: self.visibleIDs, frames: self.frames),
            .before("a")
        )
        XCTAssertTrue(state.dragSessionEnded(expectedMarker: marker))
        XCTAssertFalse(state.isDragging)
        XCTAssertNil(state.dropDestination)
        XCTAssertFalse(state.dragSessionEnded(expectedMarker: marker))

        let prepared = try self.preparedState(marker: marker)
        var pending = prepared.state
        XCTAssertFalse(pending.dragSessionEnded(expectedMarker: marker))
        XCTAssertTrue(pending.isDragging)
        XCTAssertNotNil(pending.pendingCommit)
        XCTAssertNotNil(
            pending.completeDrop(
                prepared.commit,
                payload: SubscriptionDropPayload.data(for: marker)
            )
        )
        XCTAssertFalse(pending.isDragging)
    }

    private func previewedState(marker: UUID) -> SubscriptionDropState {
        var state = SubscriptionDropState()
        _ = state.begin(sourceID: "c", visibleIDs: self.visibleIDs, marker: marker)
        _ = state.preview(locationY: 5, visibleIDs: self.visibleIDs, frames: self.frames)
        return state
    }

    private func preparedState(
        marker: UUID
    ) throws -> (state: SubscriptionDropState, commit: SubscriptionDropState.Commit) {
        var state = self.previewedState(marker: marker)
        let commit = try XCTUnwrap(
            state.prepareCommit(
                locationY: 5,
                visibleIDs: self.visibleIDs,
                frames: self.frames
            )
        )
        return (state, commit)
    }
}
