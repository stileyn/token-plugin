import CoreGraphics
import Foundation
import UniformTypeIdentifiers

enum SubscriptionDropPayload {
    static let contentType = UTType(
        exportedAs: "com.stileyn.agentusage.subscription-drag",
        conformingTo: .data
    )

    static func data(for marker: UUID) -> Data {
        var bytes = marker.uuid
        return withUnsafeBytes(of: &bytes) { Data($0) }
    }

    static func matches(_ data: Data?, marker: UUID?) -> Bool {
        guard let data, let marker else {
            return false
        }
        return data == Self.data(for: marker)
    }

    static func provider(for marker: UUID) -> NSItemProvider {
        let payload = Self.data(for: marker)
        let provider = NSItemProvider()
        provider.registerDataRepresentation(
            forTypeIdentifier: Self.contentType.identifier,
            visibility: .ownProcess
        ) { completion in
            completion(payload, nil)
            return nil
        }
        return provider
    }
}

enum SubscriptionDropDestination: Equatable, Sendable {
    case before(String)
    case after(String)

    var targetID: String {
        switch self {
        case .before(let id):
            id

        case .after(let id):
            id
        }
    }
}

struct SubscriptionDropState: Equatable, Sendable {
    struct Drag: Equatable, Sendable {
        let marker: UUID
        let sourceID: String
        let visibleIDs: [String]
    }

    struct Preview: Equatable, Sendable {
        let destination: SubscriptionDropDestination
        let visibleIDs: [String]
        let frames: [String: CGRect]
    }

    struct Commit: Equatable, Sendable {
        let marker: UUID
        let sourceID: String
        let destination: SubscriptionDropDestination
        let visibleIDs: [String]
        let frames: [String: CGRect]
        let revision: Int
    }

    struct Completion: Equatable, Sendable {
        let id: UUID
        let sourceID: String
        let destination: SubscriptionDropDestination
    }

    private(set) var drag: Drag?
    private(set) var preview: Preview?
    private(set) var pendingCommit: Commit?
    private(set) var completion: Completion?
    private var revision = 0

    var isDragging: Bool { self.drag != nil }

    var dropDestination: SubscriptionDropDestination? {
        self.preview?.destination
    }

    mutating func begin(sourceID: String, visibleIDs: [String], marker: UUID) -> UUID? {
        guard visibleIDs.contains(sourceID) else {
            return nil
        }
        self.drag = Drag(marker: marker, sourceID: sourceID, visibleIDs: visibleIDs)
        self.preview = nil
        self.pendingCommit = nil
        self.completion = nil
        self.revision &+= 1
        return marker
    }

    mutating func reconcile(visibleIDs: [String]) -> Bool {
        guard let drag else {
            return false
        }
        guard visibleIDs.contains(drag.sourceID) else {
            self.retire()
            return true
        }
        guard drag.visibleIDs != visibleIDs else {
            return false
        }
        if let preview, !visibleIDs.contains(preview.destination.targetID) {
            self.retire()
            return true
        }
        self.preview = nil
        self.drag = Drag(
            marker: drag.marker,
            sourceID: drag.sourceID,
            visibleIDs: visibleIDs
        )
        self.revision &+= 1
        return false
    }

    mutating func geometryChanged(
        visibleIDs: [String],
        frames: [String: CGRect]
    ) {
        guard let preview else {
            return
        }
        guard
            !SubscriptionDropGeometry.completeFrames(
                visibleIDs: visibleIDs,
                frames: frames
            ).isEmpty, preview.visibleIDs == visibleIDs, preview.frames == frames
        else {
            self.preview = nil
            self.revision &+= 1
            return
        }
    }

    func canPreview(
        hasConforming: Bool,
        visibleIDs: [String],
        frames: [String: CGRect]
    ) -> Bool {
        guard hasConforming, self.pendingCommit == nil, let drag,
            drag.visibleIDs == visibleIDs,
            visibleIDs.contains(drag.sourceID),
            !SubscriptionDropGeometry.completeFrames(
                visibleIDs: visibleIDs,
                frames: frames
            ).isEmpty
        else {
            return false
        }
        return true
    }

    @discardableResult
    mutating func preview(
        locationY: CGFloat,
        visibleIDs: [String],
        frames: [String: CGRect]
    ) -> SubscriptionDropDestination? {
        guard self.pendingCommit == nil, let drag,
            drag.visibleIDs == visibleIDs,
            visibleIDs.contains(drag.sourceID),
            let destination = SubscriptionDropGeometry.destination(
                locationY: locationY,
                visibleIDs: visibleIDs,
                frames: frames
            )
        else {
            self.exited()
            return nil
        }
        let next = Preview(
            destination: destination,
            visibleIDs: visibleIDs,
            frames: frames
        )
        if self.preview != next {
            self.preview = next
            self.revision &+= 1
        }
        return destination
    }

    mutating func exited() {
        guard self.pendingCommit == nil, self.preview != nil else {
            return
        }
        self.preview = nil
        self.revision &+= 1
    }

    mutating func prepareCommit(
        locationY: CGFloat,
        visibleIDs: [String],
        frames: [String: CGRect]
    ) -> Commit? {
        guard self.pendingCommit == nil, let drag, let preview,
            drag.visibleIDs == visibleIDs,
            preview.visibleIDs == visibleIDs,
            preview.frames == frames,
            visibleIDs.contains(drag.sourceID),
            visibleIDs.contains(preview.destination.targetID),
            let destination = SubscriptionDropGeometry.destination(
                locationY: locationY,
                visibleIDs: visibleIDs,
                frames: frames
            ),
            destination == preview.destination
        else {
            return nil
        }
        self.revision &+= 1
        let commit = Commit(
            marker: drag.marker,
            sourceID: drag.sourceID,
            destination: destination,
            visibleIDs: visibleIDs,
            frames: frames,
            revision: self.revision
        )
        self.pendingCommit = commit
        return commit
    }

    @discardableResult
    mutating func completeDrop(payload: Data?) -> Commit? {
        defer { self.finishDrop() }
        guard let request = self.pendingCommit, let drag,
            drag.marker == request.marker,
            drag.sourceID == request.sourceID,
            drag.visibleIDs == request.visibleIDs,
            self.revision == request.revision,
            let preview,
            preview.destination == request.destination,
            preview.visibleIDs == request.visibleIDs,
            preview.frames == request.frames,
            !SubscriptionDropGeometry.completeFrames(
                visibleIDs: request.visibleIDs,
                frames: request.frames
            ).isEmpty,
            request.visibleIDs.contains(request.sourceID),
            request.visibleIDs.contains(request.destination.targetID),
            SubscriptionDropPayload.matches(payload, marker: request.marker)
        else {
            return nil
        }
        self.completion = Completion(
            id: UUID(),
            sourceID: request.sourceID,
            destination: request.destination
        )
        return request
    }

    mutating func dragSessionEnded() -> Bool {
        guard self.pendingCommit == nil, self.drag != nil else {
            return false
        }
        self.retire()
        return true
    }

    mutating func retire() {
        self.drag = nil
        self.preview = nil
        self.pendingCommit = nil
        self.revision &+= 1
    }

    private mutating func finishDrop() {
        self.drag = nil
        self.preview = nil
        self.pendingCommit = nil
        self.revision &+= 1
    }
}

enum SubscriptionDropGeometry {
    static func completeFrames(
        visibleIDs: [String],
        frames: [String: CGRect]
    ) -> [CGRect] {
        guard !visibleIDs.isEmpty, frames.count == visibleIDs.count,
            Set(frames.keys) == Set(visibleIDs)
        else {
            return []
        }
        let ordered = visibleIDs.compactMap { frames[$0] }
        guard ordered.count == visibleIDs.count,
            ordered.allSatisfy({ frame in
                frame.width > 0 && frame.height > 0
                    && frame.minX.isFinite && frame.minY.isFinite
                    && frame.maxX.isFinite && frame.maxY.isFinite
            })
        else {
            return []
        }
        return ordered
    }

    static func insertionIndex(locationY: CGFloat, frames: [CGRect]) -> Int {
        var index = AccountLimitMetrics.zero
        for frame in frames {
            if locationY >= frame.midY {
                index += AccountLimitMetrics.one
            } else {
                break
            }
        }
        return min(max(index, AccountLimitMetrics.zero), frames.count)
    }

    static func destination(
        locationY: CGFloat,
        visibleIDs: [String],
        frames: [String: CGRect]
    ) -> SubscriptionDropDestination? {
        let ordered = completeFrames(visibleIDs: visibleIDs, frames: frames)
        guard !ordered.isEmpty, let first = visibleIDs.first, let last = visibleIDs.last else {
            return nil
        }
        let index = insertionIndex(locationY: locationY, frames: ordered)
        if index <= AccountLimitMetrics.zero {
            return .before(first)
        }
        if index >= visibleIDs.count {
            return .after(last)
        }
        return .before(visibleIDs[index])
    }

    static func markerY(
        destination: SubscriptionDropDestination,
        visibleIDs: [String],
        frames: [String: CGRect]
    ) -> CGFloat? {
        guard !completeFrames(visibleIDs: visibleIDs, frames: frames).isEmpty,
            let frame = frames[destination.targetID]
        else {
            return nil
        }
        switch destination {
        case .before:
            return frame.minY

        case .after:
            return frame.maxY
        }
    }
}
