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

    func testAuthenticatedCurrentDragCommitsOnlyOnce() {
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
        let request = state.prepareCommit(
            locationY: 5,
            visibleIDs: self.visibleIDs,
            frames: self.frames
        )
        XCTAssertEqual(request?.sourceID, "c")
        XCTAssertEqual(request?.destination, .before("a"))
        let accepted = state.completeDrop(payload: SubscriptionDropPayload.data(for: marker))
        XCTAssertEqual(accepted?.sourceID, "c")
        XCTAssertEqual(accepted?.destination, .before("a"))
        XCTAssertEqual(state.completion?.sourceID, "c")
        XCTAssertEqual(state.completion?.destination, .before("a"))
        XCTAssertFalse(state.isDragging)
        XCTAssertNil(state.pendingCommit)
        XCTAssertNil(state.completeDrop(payload: SubscriptionDropPayload.data(for: marker)))
    }

    func testMalformedWrongMarkerAndExternalInputRejectWithoutCompletion() {
        let marker = UUID()
        var malformed = self.preparedState(marker: marker)
        XCTAssertNil(malformed.completeDrop(payload: Data("client:codex".utf8)))
        XCTAssertNil(malformed.completion)
        XCTAssertFalse(malformed.isDragging)

        var wrong = self.preparedState(marker: marker)
        XCTAssertNil(wrong.completeDrop(payload: SubscriptionDropPayload.data(for: UUID())))
        XCTAssertNil(wrong.completion)
        XCTAssertFalse(wrong.isDragging)

        let externalMarker = UUID()
        var external = SubscriptionDropState()
        XCTAssertNil(
            external.prepareCommit(
                locationY: 5,
                visibleIDs: self.visibleIDs,
                frames: self.frames
            )
        )
        XCTAssertNil(
            external.completeDrop(payload: SubscriptionDropPayload.data(for: externalMarker))
        )
        XCTAssertNil(external.completion)
    }

    func testOldMarkerAfterRetireAndRestartRejectsStalePayload() {
        let oldMarker = UUID()
        var state = self.preparedState(marker: oldMarker)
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
        XCTAssertNotNil(
            state.prepareCommit(
                locationY: 5,
                visibleIDs: self.visibleIDs,
                frames: self.frames
            )
        )
        XCTAssertNil(state.completeDrop(payload: SubscriptionDropPayload.data(for: oldMarker)))
        XCTAssertNil(state.completion)
        XCTAssertFalse(state.isDragging)
    }

    func testChangedVisibleSequenceOrLostSourceOrTargetRejectsStaleCompletion() {
        let sequenceMarker = UUID()
        var sequence = self.preparedState(marker: sequenceMarker)
        XCTAssertFalse(sequence.reconcile(visibleIDs: ["a", "c", "b"]))
        XCTAssertNil(sequence.dropDestination)
        XCTAssertNil(
            sequence.completeDrop(payload: SubscriptionDropPayload.data(for: sequenceMarker))
        )
        XCTAssertNil(sequence.completion)
        XCTAssertFalse(sequence.isDragging)

        let sourceMarker = UUID()
        var source = self.preparedState(marker: sourceMarker)
        XCTAssertTrue(source.reconcile(visibleIDs: ["a", "b"]))
        XCTAssertFalse(source.isDragging)
        XCTAssertNil(source.completeDrop(payload: SubscriptionDropPayload.data(for: sourceMarker)))

        let targetMarker = UUID()
        var target = self.preparedState(marker: targetMarker)
        XCTAssertTrue(target.reconcile(visibleIDs: ["b", "c"]))
        XCTAssertFalse(target.isDragging)
        XCTAssertNil(target.completeDrop(payload: SubscriptionDropPayload.data(for: targetMarker)))

        let cancelledMarker = UUID()
        var cancelled = self.preparedState(marker: cancelledMarker)
        cancelled.retire()
        XCTAssertFalse(cancelled.isDragging)
        XCTAssertNil(
            cancelled.completeDrop(payload: SubscriptionDropPayload.data(for: cancelledMarker))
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

    func testIncompleteOrChangedGeometryRejectsCommit() {
        let marker = UUID()
        var changed = self.previewedState(marker: marker)
        XCTAssertNil(
            changed.prepareCommit(
                locationY: 5,
                visibleIDs: self.visibleIDs,
                frames: ["a": self.frames["a"] ?? .zero]
            )
        )
        var shifted = self.frames
        shifted["a"] = CGRect(x: 0, y: 4, width: 100, height: 90)
        XCTAssertNil(
            changed.prepareCommit(
                locationY: 5,
                visibleIDs: self.visibleIDs,
                frames: shifted
            )
        )
        changed.geometryChanged(visibleIDs: self.visibleIDs, frames: shifted)
        XCTAssertNil(changed.dropDestination)
        XCTAssertNil(
            changed.prepareCommit(
                locationY: 5,
                visibleIDs: self.visibleIDs,
                frames: shifted
            )
        )
        var missing = SubscriptionDropState()
        XCTAssertNotNil(missing.begin(sourceID: "c", visibleIDs: self.visibleIDs, marker: marker))
        XCTAssertNil(
            missing.preview(
                locationY: 5,
                visibleIDs: self.visibleIDs,
                frames: ["a": self.frames["a"] ?? .zero]
            )
        )
        XCTAssertNil(missing.dropDestination)
        XCTAssertNil(
            missing.prepareCommit(
                locationY: 5,
                visibleIDs: self.visibleIDs,
                frames: self.frames
            )
        )
    }

    func testExitReentryOutsideFinishAndPendingRetirement() {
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
        XCTAssertTrue(state.dragSessionEnded())
        XCTAssertFalse(state.isDragging)
        XCTAssertNil(state.dropDestination)
        XCTAssertFalse(state.dragSessionEnded())

        var pending = self.preparedState(marker: marker)
        XCTAssertFalse(pending.dragSessionEnded())
        XCTAssertTrue(pending.isDragging)
        XCTAssertNotNil(pending.pendingCommit)
        XCTAssertNotNil(
            pending.completeDrop(payload: SubscriptionDropPayload.data(for: marker))
        )
        XCTAssertFalse(pending.isDragging)
    }

    private func previewedState(marker: UUID) -> SubscriptionDropState {
        var state = SubscriptionDropState()
        _ = state.begin(sourceID: "c", visibleIDs: self.visibleIDs, marker: marker)
        _ = state.preview(locationY: 5, visibleIDs: self.visibleIDs, frames: self.frames)
        return state
    }

    private func preparedState(marker: UUID) -> SubscriptionDropState {
        var state = self.previewedState(marker: marker)
        _ = state.prepareCommit(
            locationY: 5,
            visibleIDs: self.visibleIDs,
            frames: self.frames
        )
        return state
    }
}
