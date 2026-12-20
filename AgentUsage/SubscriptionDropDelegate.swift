import SwiftUI
import UniformTypeIdentifiers

struct SubscriptionDropDelegate: DropDelegate {
    @Binding var state: SubscriptionDropState
    let visibleIDs: [String]
    let frames: [String: CGRect]

    func validateDrop(info: DropInfo) -> Bool {
        self.state.canPreview(
            hasConforming: info.hasItemsConforming(to: [SubscriptionDropPayload.contentType]),
            visibleIDs: self.visibleIDs,
            frames: self.frames
        )
    }

    func dropEntered(info: DropInfo) {
        guard self.validateDrop(info: info) else {
            self.state.exited()
            return
        }
        self.state.preview(
            locationY: info.location.y,
            visibleIDs: self.visibleIDs,
            frames: self.frames
        )
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard self.validateDrop(info: info) else {
            self.state.exited()
            return DropProposal(operation: .forbidden)
        }
        guard
            self.state.preview(
                locationY: info.location.y,
                visibleIDs: self.visibleIDs,
                frames: self.frames
            ) != nil
        else {
            return DropProposal(operation: .forbidden)
        }
        return DropProposal(operation: .move)
    }

    func dropExited(info _: DropInfo) {
        self.state.exited()
    }

    func performDrop(info: DropInfo) -> Bool {
        guard self.state.isDragging else {
            return false
        }
        let providers = info.itemProviders(for: [SubscriptionDropPayload.contentType])
        guard providers.count == 1, let provider = providers.first,
            let commit = self.state.prepareCommit(
                locationY: info.location.y,
                visibleIDs: self.visibleIDs,
                frames: self.frames
            )
        else {
            self.state.retire()
            return false
        }
        let binding = self.$state
        provider.loadDataRepresentation(
            forTypeIdentifier: SubscriptionDropPayload.contentType.identifier
        ) { data, error in
            let payload = error == nil ? data : nil
            Task { @MainActor in
                _ = binding.wrappedValue.completeDrop(commit, payload: payload)
            }
        }
        return true
    }
}
