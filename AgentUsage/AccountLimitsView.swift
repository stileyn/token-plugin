import SwiftUI
import UniformTypeIdentifiers

struct AccountLimitsView: View {
    let providers: [ProviderUsage]
    let updated: String?
    let emptyState: AccountLimitsEmptyState
    let onMove: ((String, Int) -> Void)?
    let onDropMove: ((String, Int) -> Void)?
    let onHide: ((String) -> Void)?
    let onManageSubscriptions: (() -> Void)?
    let dragGeneration: Int
    let onBeginDrag: (() -> Void)?
    let onEndDrag: (() -> Void)?
    @State private var draggingID: String?
    @State private var dropTarget: Int?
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
            self.draggingID = nil
            self.dropTarget = nil
        }
        .onChange(of: self.providers.map(\.subscriptionID)) { previous, current in
            self.retainFocus(previous: previous, current: current)
        }
        .onDisappear {
            self.draggingID = nil
            self.dropTarget = nil
        }
    }

    private var header: some View {
        HStack {
            Text(self.updated.map { "Account limits · Updated \($0)" } ?? "Account limits")
                .font(.caption)
                .foregroundStyle(.secondary)
                .dashboardLayoutFrame("overview-limits-updated")
            Spacer()
            Text("Used")
                .frame(width: AccountLimitMetrics.usedWidth, alignment: .trailing)
            Text("Resets in")
                .frame(width: AccountLimitMetrics.resetWidth, alignment: .trailing)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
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
        let delegate = SubscriptionDropDelegate(
            draggingID: self.$draggingID,
            dropTarget: self.$dropTarget,
            providers: self.providers,
            frames: self.blockFrames,
            commit: self.onDropMove,
            end: self.onEndDrag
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
        }
        .overlay(alignment: .topLeading) {
            if let target = self.dropTarget, let markerY = self.markerY(target: target) {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(height: AccountLimitMetrics.markerHeight)
                    .frame(maxWidth: .infinity)
                    .offset(y: markerY)
                    .accessibilityHidden(true)
                    .dashboardLayoutFrame("quota-insertion-marker")
            }
        }
        .onDrop(of: [UTType.utf8PlainText], delegate: delegate)
    }

    init(providers: [ProviderUsage], updated: String?) {
        self.init(
            providers: providers,
            updated: updated,
            emptyState: .noConnections,
            onMove: nil,
            onDropMove: nil,
            onHide: nil,
            onManageSubscriptions: nil,
            dragGeneration: AccountLimitMetrics.zero,
            onBeginDrag: nil,
            onEndDrag: nil
        )
    }

    init(
        providers: [ProviderUsage],
        updated: String?,
        emptyState: AccountLimitsEmptyState,
        onManageSubscriptions: (() -> Void)?
    ) {
        self.init(
            providers: providers,
            updated: updated,
            emptyState: emptyState,
            onMove: nil,
            onDropMove: nil,
            onHide: nil,
            onManageSubscriptions: onManageSubscriptions,
            dragGeneration: AccountLimitMetrics.zero,
            onBeginDrag: nil,
            onEndDrag: nil
        )
    }

    init(
        providers: [ProviderUsage],
        updated: String?,
        emptyState: AccountLimitsEmptyState,
        onMove: ((String, Int) -> Void)?,
        onDropMove: ((String, Int) -> Void)?,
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
            onMove: self.onMove,
            onHide: self.onHide,
            focusedProvider: self.$focusedProvider
        ) {
            self.draggingID = provider.subscriptionID
            self.dropTarget = nil
            self.onBeginDrag?()
            return self.dragItemProvider(provider.subscriptionID)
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

    private func dragItemProvider(_ token: String) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(
            forTypeIdentifier: UTType.utf8PlainText.identifier,
            visibility: .ownProcess
        ) { completion in
            completion(Data(token.utf8), nil)
            return nil
        }
        return provider
    }

    private func markerY(target: Int) -> CGFloat? {
        let frames = self.providers.compactMap { self.blockFrames[$0.subscriptionID] }
        return SubscriptionDropGeometry.markerY(target: target, frames: frames)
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
