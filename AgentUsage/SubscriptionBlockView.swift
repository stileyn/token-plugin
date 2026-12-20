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

struct SubscriptionBlockView: View {
    let provider: ProviderUsage
    let index: Int
    let count: Int
    let onMove: ((String, Int) -> Void)?
    let onHide: ((String) -> Void)?
    let focusedProvider: FocusState<String?>.Binding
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
