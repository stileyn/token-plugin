import SwiftUI
import UniformTypeIdentifiers

struct SubscriptionDropDelegate: DropDelegate {
    @Binding var draggingID: String?
    @Binding var dropTarget: Int?
    let providers: [ProviderUsage]
    let frames: [String: CGRect]
    let commit: ((String, Int) -> Void)?
    let end: (() -> Void)?

    private var visibleIDs: [String] {
        self.providers.map(\.subscriptionID)
    }

    private var orderedFrames: [CGRect] {
        self.providers.compactMap { self.frames[$0.subscriptionID] }
    }

    func validateDrop(info: DropInfo) -> Bool {
        SubscriptionDropGeometry.acceptsDrop(
            source: self.draggingID,
            visibleIDs: self.visibleIDs,
            hasProviders: !info.itemProviders(for: [UTType.utf8PlainText]).isEmpty
        )
    }

    func dropEntered(info: DropInfo) {
        guard self.validateDrop(info: info) else {
            self.dropTarget = nil
            return
        }
        self.dropTarget = SubscriptionDropGeometry.insertionIndex(
            locationY: info.location.y,
            frames: self.orderedFrames
        )
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard self.validateDrop(info: info) else {
            self.dropTarget = nil
            return DropProposal(operation: .forbidden)
        }
        self.dropTarget = SubscriptionDropGeometry.insertionIndex(
            locationY: info.location.y,
            frames: self.orderedFrames
        )
        return DropProposal(operation: .move)
    }

    func dropExited(info _: DropInfo) {
        self.dropTarget = nil
    }

    func performDrop(info: DropInfo) -> Bool {
        guard self.validateDrop(info: info), let source = self.draggingID else {
            return false
        }
        let target = SubscriptionDropGeometry.insertionIndex(
            locationY: info.location.y,
            frames: self.orderedFrames
        )
        self.commit?(source, target)
        self.draggingID = nil
        self.dropTarget = nil
        self.end?()
        return true
    }
}
