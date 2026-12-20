import SwiftUI

struct AccountLimitsView: View {
    let providers: [ProviderUsage]
    let updated: String?
    let emptyState: AccountLimitsEmptyState
    let onMove: ((String, Int) -> Void)?
    let onDropMove: ((String, SubscriptionDropDestination) -> Void)?
    let onHide: ((String) -> Void)?
    let onManageSubscriptions: (() -> Void)?
    let dragGeneration: Int
    let onBeginDrag: (() -> Void)?
    let onEndDrag: (() -> Void)?
    @State private var dragState = SubscriptionDropState()
    @State private var blockFrames: [String: CGRect] = [:]
    @FocusState private var focusedProvider: String?
    @FocusState private var managesFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: AccountLimitMetrics.sectionSpacing) {
            self.header
            if self.providers.isEmpty {
                self.emptyContent
            } else {
                self.blocks
            }
        }
        .onChange(of: self.dragGeneration) {
            self.dragState.retire()
        }
        .onChange(of: self.dragState.completion) { _, completion in
            guard let completion, self.dragState.consume(completion) else {
                return
            }
            self.performDrop(completion)
        }
        .onChange(of: self.dragState.isDragging) { _, dragging in
            if !dragging {
                self.onEndDrag?()
            }
        }
        .onChange(of: self.providers.map(\.subscriptionID)) { previous, current in
            self.retainFocus(previous: previous, current: current)
            if self.dragState.reconcile(visibleIDs: current) {
                self.onEndDrag?()
            }
        }
        .onDisappear {
            let wasDragging = self.dragState.isDragging
            self.dragState.retire()
            if wasDragging {
                self.onEndDrag?()
            }
        }
    }

    @ViewBuilder private var emptyContent: some View {
        if self.emptyState == .allHidden {
            VStack(alignment: .leading, spacing: AccountLimitMetrics.compactSpacing) {
                Text("All subscriptions hidden")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("quota-all-hidden")
                    .dashboardLayoutFrame("quota-all-hidden")
                Button("Manage subscriptions") {
                    self.onManageSubscriptions?()
                }
                .disabled(self.onManageSubscriptions == nil)
                .focused(self.$managesFocused)
                .accessibilityIdentifier("quota-manage-subscriptions")
                .dashboardLayoutFrame("quota-manage-subscriptions")
            }
        } else {
            Text("No account connections")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var blocks: some View {
        let visibleIDs = self.providers.map(\.subscriptionID)
        let delegate = SubscriptionDropDelegate(
            state: self.$dragState,
            visibleIDs: visibleIDs,
            frames: self.blockFrames
        )
        return VStack(alignment: .leading, spacing: AccountLimitMetrics.providerSpacing) {
            ForEach(Array(self.providers.enumerated()), id: \.element.id) { index, provider in
                if index > AccountLimitMetrics.zero {
                    Divider()
                }
                self.block(provider, index: index)
            }
        }
        .coordinateSpace(name: "quota-subscription-blocks")
        .onPreferenceChange(SubscriptionBlockFramePreferenceKey.self) { frames in
            self.blockFrames = frames
            self.dragState.geometryChanged(
                visibleIDs: self.providers.map(\.subscriptionID),
                frames: frames
            )
        }
        .overlay(alignment: .topLeading) {
            if let destination = self.dragState.dropDestination {
                if let markerY = SubscriptionDropGeometry.markerY(
                    destination: destination,
                    visibleIDs: visibleIDs,
                    frames: self.blockFrames
                ) {
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(height: AccountLimitMetrics.markerHeight)
                        .frame(maxWidth: .infinity)
                        .offset(y: markerY)
                        .accessibilityHidden(true)
                        .dashboardLayoutFrame("quota-insertion-marker")
                }
            }
        }
        .onDrop(of: [SubscriptionDropPayload.contentType], delegate: delegate)
    }

    init(
        providers: [ProviderUsage],
        updated: String?,
        emptyState: AccountLimitsEmptyState,
        onMove: ((String, Int) -> Void)?,
        onDropMove: ((String, SubscriptionDropDestination) -> Void)?,
        onHide: ((String) -> Void)?,
        onManageSubscriptions: (() -> Void)?,
        dragGeneration: Int,
        onBeginDrag: (() -> Void)?,
        onEndDrag: (() -> Void)?
    ) {
        self.providers = providers
        self.updated = updated
        self.emptyState = emptyState
        self.onMove = onMove
        self.onDropMove = onDropMove
        self.onHide = onHide
        self.onManageSubscriptions = onManageSubscriptions
        self.dragGeneration = dragGeneration
        self.onBeginDrag = onBeginDrag
        self.onEndDrag = onEndDrag
    }

    private func block(_ provider: ProviderUsage, index: Int) -> some View {
        SubscriptionBlockView(
            provider: provider,
            index: index,
            count: self.providers.count,
            onMove: self.performMove,
            onHide: self.performHide,
            focusedProvider: self.$focusedProvider,
            dragState: self.$dragState,
            onEndDrag: self.onEndDrag
        ) {
            let visibleIDs = self.providers.map(\.subscriptionID)
            guard
                let marker = self.dragState.begin(
                    sourceID: provider.subscriptionID,
                    visibleIDs: visibleIDs,
                    marker: UUID()
                )
            else {
                return NSItemProvider()
            }
            self.onBeginDrag?()
            return SubscriptionDropPayload.provider(for: marker)
        }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: SubscriptionBlockFramePreferenceKey.self,
                    value: [
                        provider.subscriptionID: proxy.frame(
                            in: .named("quota-subscription-blocks")
                        )
                    ]
                )
            }
        )
    }

    private func performMove(_ token: String, offset: Int) {
        guard let onMove = self.onMove,
            let feedback = SubscriptionLayoutInteraction.move(
                token: token,
                name: self.name(for: token),
                offset: offset,
                visibleIDs: self.providers.map(\.subscriptionID)
            )
        else {
            return
        }
        self.apply(feedback) { onMove(token, offset) }
    }

    private func performHide(_ token: String) {
        guard let onHide = self.onHide,
            let feedback = SubscriptionLayoutInteraction.hide(
                token: token,
                name: self.name(for: token),
                visibleIDs: self.providers.map(\.subscriptionID)
            )
        else {
            return
        }
        self.apply(feedback) { onHide(token) }
    }

    private func performDrop(_ completion: SubscriptionDropState.Completion) {
        guard let onDropMove = self.onDropMove,
            let feedback = SubscriptionLayoutInteraction.move(
                token: completion.sourceID,
                name: self.name(for: completion.sourceID),
                destination: completion.destination,
                visibleIDs: self.providers.map(\.subscriptionID)
            )
        else {
            return
        }
        self.apply(feedback) { onDropMove(completion.sourceID, completion.destination) }
    }

    private func apply(_ feedback: SubscriptionLayoutFeedback, action: () -> Void) {
        action()
        switch feedback.focus {
        case .block(let token):
            self.managesFocused = false
            self.focusedProvider = token

        case .manageSubscriptions:
            self.focusedProvider = nil
            self.managesFocused = true

        case .settingsEntry:
            break
        }
        SubscriptionLayoutInteraction.announce(feedback.announcement)
    }

    private func retainFocus(previous: [String], current: [String]) {
        guard let focused = self.focusedProvider, !current.contains(focused) else {
            if current.isEmpty, !previous.isEmpty {
                self.managesFocused = true
            }
            return
        }
        guard let index = previous.firstIndex(of: focused), !current.isEmpty else {
            self.focusedProvider = nil
            self.managesFocused = true
            return
        }
        self.focusedProvider = current[min(index, current.count - 1)]
        self.managesFocused = false
    }
}
