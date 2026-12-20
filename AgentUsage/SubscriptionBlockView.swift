import AppKit
import Foundation
import SwiftUI

private struct MeterTrack: View {
    let ratio: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(AccountLimitMetrics.trackOpacity))
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: geometry.size.width * self.ratio, alignment: .leading)
            }
        }
        .frame(height: AccountLimitMetrics.meterHeight)
        .frame(maxWidth: .infinity)
    }
}

private struct QuotaWindowRow: View {
    let providerID: String
    let window: QuotaWindow

    var body: some View {
        VStack(alignment: .leading, spacing: AccountLimitMetrics.compactSpacing) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AccountLimitMetrics.meterSpacing) {
                    Text(self.window.displayName)
                        .frame(width: AccountLimitMetrics.windowWidth, alignment: .leading)
                    self.meter
                    Text(self.window.usedText)
                        .frame(width: AccountLimitMetrics.usedWidth, alignment: .trailing)
                    Text(self.window.resetText)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: AccountLimitMetrics.resetWidth, alignment: .trailing)
                }
                VStack(alignment: .leading, spacing: AccountLimitMetrics.compactSpacing) {
                    HStack {
                        Text(self.window.displayName)
                        Spacer()
                        Text(self.window.usedText)
                    }
                    self.meter
                    Text(self.window.resetText)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let detail = self.window.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
        .monospacedDigit()
        .dashboardLayoutFrame("quota-\(self.providerID)-\(self.window.id)")
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("quota-\(self.providerID)-\(self.window.id)")
        .accessibilityLabel(self.window.accessibilityDescription)
    }

    private var meter: some View {
        Group {
            if let ratio = self.window.usedRatio {
                MeterTrack(ratio: ratio)
            } else {
                Text("No meter")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityHidden(true)
    }
}

enum SubscriptionFocusTarget: Equatable, Sendable {
    case block(String)
    case manageSubscriptions
    case settingsEntry(String)
}

struct SubscriptionLayoutFeedback: Equatable, Sendable {
    let focus: SubscriptionFocusTarget
    let announcement: String
}

struct SubscriptionDragSessionModifier: ViewModifier {
    @Binding var state: SubscriptionDropState
    let onEnd: () -> Void

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.modifier(
                ModernSubscriptionDragSessionModifier(state: self.$state, onEnd: self.onEnd)
            )
        } else {
            content
        }
    }
}

@available(macOS 26.0, *)
private struct ModernSubscriptionDragSessionModifier: ViewModifier {
    @Binding var state: SubscriptionDropState
    let onEnd: () -> Void
    @State private var markers: [DragSession.ID: UUID] = [:]

    func body(content: Content) -> some View {
        content.onDragSessionUpdated { session in
            switch session.phase {
            case .initial, .active:
                if self.markers[session.id] == nil, let marker = self.state.drag?.marker {
                    self.markers[session.id] = marker
                }

            case .ended, .dataTransferCompleted:
                let marker = self.markers.removeValue(forKey: session.id)
                if self.state.dragSessionEnded(expectedMarker: marker) {
                    self.onEnd()
                }

            @unknown default:
                break
            }
        }
    }
}

enum SubscriptionLayoutInteraction {
    static func move(
        token: String,
        name: String,
        offset: Int,
        visibleIDs: [String]
    ) -> SubscriptionLayoutFeedback? {
        guard let index = visibleIDs.firstIndex(of: token),
            visibleIDs.indices.contains(index + offset)
        else {
            return nil
        }
        let position = index + offset
        return SubscriptionLayoutFeedback(
            focus: .block(token),
            announcement: "\(name) moved to position \(position + 1) of \(visibleIDs.count)."
        )
    }

    static func move(
        token: String,
        name: String,
        destination: SubscriptionDropDestination,
        visibleIDs: [String]
    ) -> SubscriptionLayoutFeedback? {
        guard let source = visibleIDs.firstIndex(of: token),
            let target = visibleIDs.firstIndex(of: destination.targetID)
        else {
            return nil
        }
        let boundary: Int
        switch destination {
        case .before:
            boundary = target

        case .after:
            boundary = target + 1
        }
        let adjusted = boundary > source ? boundary - 1 : boundary
        guard adjusted != source else {
            return nil
        }
        return SubscriptionLayoutFeedback(
            focus: .block(token),
            announcement: "\(name) moved to position \(adjusted + 1) of \(visibleIDs.count)."
        )
    }

    static func hide(
        token: String,
        name: String,
        visibleIDs: [String]
    ) -> SubscriptionLayoutFeedback? {
        guard let index = visibleIDs.firstIndex(of: token) else {
            return nil
        }
        let remaining = visibleIDs.filter { $0 != token }
        guard !remaining.isEmpty else {
            return SubscriptionLayoutFeedback(
                focus: .manageSubscriptions,
                announcement:
                    "\(name) hidden. All subscriptions hidden. Manage subscriptions is available."
            )
        }
        let neighbor = remaining[min(index, remaining.count - 1)]
        return SubscriptionLayoutFeedback(
            focus: .block(neighbor),
            announcement:
                "\(name) hidden. \(remaining.count) of \(visibleIDs.count) subscriptions shown."
        )
    }

    static func show(
        token: String,
        name: String,
        isConnected: Bool
    ) -> SubscriptionLayoutFeedback {
        SubscriptionLayoutFeedback(
            focus: .settingsEntry(token),
            announcement: isConnected
                ? "\(name) shown in panel."
                : "\(name) shown in panel. Connection required."
        )
    }

    @MainActor
    static func announce(_ message: String) {
        NSAccessibility.post(
            element: NSApplication.shared,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ]
        )
    }
}

struct SubscriptionBlockView: View {
    let provider: ProviderUsage
    let index: Int
    let count: Int
    let onMove: ((String, Int) -> Void)?
    let onHide: ((String) -> Void)?
    let focusedProvider: FocusState<String?>.Binding
    @Binding var dragState: SubscriptionDropState
    let onEndDrag: (() -> Void)?
    let dragProvider: () -> NSItemProvider
    @State private var isHovered = false

    private var isFocused: Bool {
        self.focusedProvider.wrappedValue == self.provider.subscriptionID
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AccountLimitMetrics.rowSpacing) {
            HStack(alignment: .firstTextBaseline, spacing: AccountLimitMetrics.compactSpacing) {
                self.draggableHeader
                self.menu
            }
            if let status = self.provider.status {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("quota-provider-status-\(self.provider.id)")
            }
            VStack(spacing: AccountLimitMetrics.rowSpacing) {
                ForEach(self.provider.windows) { window in
                    QuotaWindowRow(providerID: self.provider.id, window: window)
                }
            }
        }
        .dashboardLayoutFrame("quota-provider-\(self.provider.id)")
    }

    private var draggableHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: AccountLimitMetrics.compactSpacing) {
            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundStyle(.secondary)
                .opacity(self.isHovered || self.isFocused ? 1 : 0)
                .frame(width: AccountLimitMetrics.gripWidth)
                .accessibilityHidden(true)
                .dashboardLayoutFrame("quota-grip-\(self.provider.id)")
            Text(self.provider.name)
                .font(.headline)
            if let plan = self.provider.plan {
                Text(plan)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { self.isHovered = $0 }
        .focusable()
        .focused(self.focusedProvider, equals: self.provider.subscriptionID)
        .accessibilityLabel(
            "\(self.provider.name), position \(self.index + AccountLimitMetrics.one) of \(self.count)"
        )
        .dashboardLayoutFrame("quota-header-\(self.provider.id)")
        .onDrag { self.dragProvider() }
        .modifier(
            SubscriptionDragSessionModifier(state: self.$dragState) {
                self.onEndDrag?()
            }
        )
    }

    private var menu: some View {
        Menu {
            Button("Move Up") {
                self.onMove?(self.provider.subscriptionID, -AccountLimitMetrics.one)
            }
            .disabled(self.index == AccountLimitMetrics.zero)
            .accessibilityIdentifier("quota-move-up-\(self.provider.id)")
            Button("Move Down") {
                self.onMove?(self.provider.subscriptionID, AccountLimitMetrics.one)
            }
            .disabled(self.index + AccountLimitMetrics.one >= self.count)
            .accessibilityIdentifier("quota-move-down-\(self.provider.id)")
            Divider()
            Button("Hide") {
                self.onHide?(self.provider.subscriptionID)
            }
            .accessibilityIdentifier("quota-hide-\(self.provider.id)")
        } label: {
            Image(systemName: "ellipsis")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(
                    width: AccountLimitMetrics.menuWidth,
                    height: AccountLimitMetrics.menuHeight
                )
                .accessibilityLabel("Subscription actions for \(self.provider.name)")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Subscription actions for \(self.provider.name)")
        .accessibilityValue(
            "Position \(self.index + AccountLimitMetrics.one) of \(self.count)"
        )
        .accessibilityIdentifier("quota-menu-\(self.provider.id)")
        .dashboardLayoutFrame("quota-menu-\(self.provider.id)")
    }
}

extension AccountLimitsView {
    var header: some View {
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

    func name(for token: String) -> String {
        self.providers.first { $0.subscriptionID == token }?.name ?? "Subscription"
    }
}
