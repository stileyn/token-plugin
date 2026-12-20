import CoreGraphics
import XCTest

@MainActor
final class SubscriptionDropOwnershipTests: XCTestCase {
    private typealias Commit = SubscriptionDropState.Commit

    private let visibleIDs = ["a", "b", "c"]
    private let frames: [String: CGRect] = [
        "a": CGRect(x: 0, y: 0, width: 100, height: 90),
        "b": CGRect(x: 0, y: 100, width: 100, height: 90),
        "c": CGRect(x: 0, y: 200, width: 100, height: 90),
    ]

    func testLateCallbackForPreviousDragLeavesCurrentDragIntact() throws {
        let oldMarker = UUID()
        var state = SubscriptionDropState()
        let oldCommit = try self.prepare(marker: oldMarker, state: &state)
        state.retire()
        let newMarker = UUID()
        let newCommit = try self.prepare(marker: newMarker, state: &state)
        XCTAssertNotNil(oldCommit)
        XCTAssertNil(
            state.completeDrop(oldCommit, payload: SubscriptionDropPayload.data(for: oldMarker))
        )
        XCTAssertEqual(state.pendingCommit, newCommit)
        XCTAssertTrue(state.isDragging)
        XCTAssertNil(state.completion)
        XCTAssertNotNil(
            state.completeDrop(newCommit, payload: SubscriptionDropPayload.data(for: newMarker))
        )
        XCTAssertEqual(state.completion?.sourceID, "c")
        XCTAssertFalse(state.isDragging)
    }

    func testLateErrorLeavesCurrentDragAndMalformedCurrentInputRejectsIt() throws {
        let oldMarker = UUID()
        var state = SubscriptionDropState()
        let oldCommit = try self.prepare(marker: oldMarker, state: &state)
        state.retire()
        let newMarker = UUID()
        let newCommit = try self.prepare(marker: newMarker, state: &state)
        XCTAssertNil(state.completeDrop(oldCommit, payload: nil))
        XCTAssertEqual(state.pendingCommit, newCommit)
        XCTAssertTrue(state.isDragging)
        XCTAssertNil(state.completion)
        XCTAssertNil(
            state.completeDrop(newCommit, payload: Data("client:codex".utf8))
        )
        XCTAssertNil(state.pendingCommit)
        XCTAssertNil(state.completion)
        XCTAssertFalse(state.isDragging)
    }

    func testCancelledBeforeDeliveryClearsCompletionAndRejectsDelivery() throws {
        let marker = UUID()
        var state = SubscriptionDropState()
        let commit = try self.prepare(marker: marker, state: &state)
        XCTAssertNotNil(
            state.completeDrop(commit, payload: SubscriptionDropPayload.data(for: marker))
        )
        let completion = try XCTUnwrap(state.completion)
        state.retire()
        XCTAssertNil(state.completion)
        XCTAssertFalse(state.consume(completion))
        XCTAssertNil(state.completion)

        var once = SubscriptionDropState()
        let onceCommit = try self.prepare(marker: marker, state: &once)
        XCTAssertNotNil(
            once.completeDrop(onceCommit, payload: SubscriptionDropPayload.data(for: marker))
        )
        let delivered = try XCTUnwrap(once.completion)
        XCTAssertTrue(once.consume(delivered))
        XCTAssertFalse(once.consume(delivered))
    }

    func testLateSourceEndEventIsIsolatedByDragIdentity() throws {
        let oldMarker = UUID()
        var state = SubscriptionDropState()
        XCTAssertNotNil(
            state.begin(sourceID: "c", visibleIDs: self.visibleIDs, marker: oldMarker)
        )
        XCTAssertNotNil(
            state.preview(locationY: 5, visibleIDs: self.visibleIDs, frames: self.frames)
        )
        XCTAssertTrue(state.dragSessionEnded(expectedMarker: oldMarker))
        let newMarker = UUID()
        XCTAssertNotNil(
            state.begin(sourceID: "c", visibleIDs: self.visibleIDs, marker: newMarker)
        )
        XCTAssertNotNil(
            state.preview(locationY: 5, visibleIDs: self.visibleIDs, frames: self.frames)
        )
        XCTAssertFalse(state.dragSessionEnded(expectedMarker: oldMarker))
        XCTAssertFalse(state.dragSessionEnded(expectedMarker: nil))
        XCTAssertTrue(state.isDragging)
        XCTAssertTrue(state.dragSessionEnded(expectedMarker: newMarker))
        XCTAssertFalse(state.isDragging)

        let pendingMarker = UUID()
        let prepared = try self.prepareWithPreview(marker: pendingMarker)
        var pending = prepared.state
        XCTAssertFalse(pending.dragSessionEnded(expectedMarker: oldMarker))
        XCTAssertEqual(pending.pendingCommit, prepared.commit)
        XCTAssertTrue(pending.isDragging)
        XCTAssertFalse(pending.dragSessionEnded(expectedMarker: pendingMarker))
        XCTAssertEqual(pending.pendingCommit, prepared.commit)
        XCTAssertTrue(pending.isDragging)
    }

    private func prepare(marker: UUID, state: inout SubscriptionDropState) throws -> Commit {
        _ = state.begin(sourceID: "c", visibleIDs: self.visibleIDs, marker: marker)
        _ = state.preview(locationY: 5, visibleIDs: self.visibleIDs, frames: self.frames)
        return try XCTUnwrap(
            state.prepareCommit(
                locationY: 5,
                visibleIDs: self.visibleIDs,
                frames: self.frames
            )
        )
    }

    private func prepareWithPreview(
        marker: UUID
    ) throws -> (state: SubscriptionDropState, commit: Commit) {
        var state = SubscriptionDropState()
        let commit = try self.prepare(marker: marker, state: &state)
        return (state, commit)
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

    private func previewedState(marker: UUID) -> SubscriptionDropState {
        var state = SubscriptionDropState()
        _ = state.begin(sourceID: "c", visibleIDs: self.visibleIDs, marker: marker)
        _ = state.preview(locationY: 5, visibleIDs: self.visibleIDs, frames: self.frames)
        return state
    }
}
