import AppKit
import SwiftUI

extension DashboardView {
    var panel: some View {
        Group {
            if self.model.selection.page == .statistics {
                UsageStatisticsView(
                    snapshot: self.model.snapshot,
                    selection: self.model.selection,
                    onBack: { self.model.showOverview() },
                    onClose: self.onDismiss,
                    onScope: { self.model.selectScope($0) },
                    onPeriod: { self.model.selectPeriod($0) },
                    onRefresh: { self.model.refresh() }
                )
            } else {
                self.overview
            }
        }
        .frame(maxWidth: PanelLayout.preferredWidth)
        .dashboardLayoutFrame("dashboard-panel")
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            self.model.history?.calendarChanged()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            self.model.history?.calendarChanged()
        }
        .onChange(of: self.model.isRefreshing) { self.reportRefreshState() }
        .onPreferenceChange(
            ControlHeightPreferenceKey.self,
            perform: self.updateMinimumControlHeight
        )
        .onPreferenceChange(OverviewScrollOffsetPreferenceKey.self) { offset in
            guard self.model.selection.page == .overview else {
                return
            }
            self.currentOverviewScrollOffset = max(0, offset)
        }
        .onPreferenceChange(OverviewViewportHeightPreferenceKey.self) { height in
            if self.model.selection.page == .overview {
                self.currentOverviewViewportHeight = max(0, height)
            }
        }
        .onChange(of: self.model.selection.overviewRestoration) { _, token in
            if token == 0 {
                self.currentOverviewRestorationToken = 0
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSApplication.didChangeScreenParametersNotification
            )
        ) { _ in self.onDisplayChange() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMoveNotification)) { _ in
            self.onDisplayChange()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSWindow.didChangeBackingPropertiesNotification
            )
        ) { _ in self.onDisplayChange() }
    }

    var overview: some View {
        ViewThatFits(in: .vertical) {
            self.inlineOverview
            self.detailScrollingOverview
            self.wholePanelOverview
        }
    }

    var detailScrollingOverview: some View {
        FlexibleRegionLayout(
            flexibleIndex: 1,
            minimumFlexibleHeight: self.currentMinimumControlHeight
        ) {
            self.overviewHeaderRegion
            self.detailScrollingBody
            self.overviewFooterRegion
        }
    }

    var detailScrollingBody: some View {
        ScrollViewReader { proxy in
            ScrollView { self.trackedOverviewContent }
                .coordinateSpace(name: "overview-scroll")
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: OverviewViewportHeightPreferenceKey.self,
                            value: Double(proxy.size.height)
                        )
                    }
                )
                .task(id: self.model.selection.overviewRestoration) {
                    self.restoreOverview(using: proxy)
                }
        }
        .dashboardLayoutFrame("dashboard-scroll-body")
        .background(self.scrollAreaBackground)
    }

    var wholePanelOverview: some View {
        ScrollViewReader { proxy in
            ScrollView { self.trackedInlineOverview }
                .coordinateSpace(name: "overview-scroll")
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: OverviewViewportHeightPreferenceKey.self,
                            value: Double(proxy.size.height)
                        )
                    }
                )
                .task(id: self.model.selection.overviewRestoration) {
                    self.restoreOverview(using: proxy)
                }
        }
        .dashboardLayoutFrame("dashboard-scroll-body")
        .background(self.scrollAreaBackground)
    }

    var overviewHeaderRegion: some View {
        VStack(spacing: 0) {
            self.header
            Divider()
        }
    }

    var overviewFooterRegion: some View {
        VStack(spacing: 0) {
            Divider()
            self.footer
        }
    }

    var trackedOverviewContent: some View {
        self.overviewContent
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: OverviewScrollOffsetPreferenceKey.self,
                        value: -Double(proxy.frame(in: .named("overview-scroll")).minY)
                    )
                }
            )
    }

    var trackedInlineOverview: some View {
        self.inlineOverview
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: OverviewScrollOffsetPreferenceKey.self,
                        value: -Double(proxy.frame(in: .named("overview-scroll")).minY)
                    )
                }
            )
    }

    var inlineOverview: some View {
        VStack(spacing: 0) {
            self.header
            Divider()
            self.overviewContent
                .dashboardLayoutFrame("dashboard-scroll-body")
                .background(self.scrollAreaBackground)
            Divider()
            self.footer
        }
        .dashboardLayoutFrame("dashboard-whole-panel-content")
    }

    var header: some View {
        RotatingHeaderView(
            phrases: self.model.snapshot.presentationHeaderPhrases,
            isRefreshing: self.model.isRefreshing
        ) { self.model.refresh() }
        .padding(.horizontal, DashboardMetrics.horizontalPadding)
        .padding(.top, DashboardMetrics.sectionPadding)
        .dashboardLayoutFrame("dashboard-header")
    }

    var overviewContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            self.accountLimitsSection
            Divider()
            self.periodsSection
        }
        .padding(.horizontal, DashboardMetrics.horizontalPadding)
    }

    private var accountLimitsSection: some View {
        AccountLimitsView(
            providers: self.model.snapshot.providers,
            updated: self.model.snapshot.accountUpdated,
            emptyState: self.model.accountLimitsEmptyState,
            onMove: { token, offset in
                _ = self.model.quota?.moveSubscription(token, .adjacent(offset))
            },
            onDropMove: { token, destination in
                _ = self.model.quota?.moveSubscription(token, .destination(destination))
            },
            onHide: { token in
                _ = self.model.quota?.setSubscriptionVisible(false, token: token)
            },
            onManageSubscriptions: {
                self.onDismiss()
                self.onOpenSubscriptions()
            },
            dragGeneration: self.model.subscriptionDragGeneration,
            onBeginDrag: { self.model.beginSubscriptionDrag() },
            onEndDrag: { self.model.endSubscriptionDrag() }
        )
        .padding(.vertical, DashboardMetrics.sectionPadding)
    }

    private var periodsSection: some View {
        OverviewPeriodsView(
            periods: self.model.snapshot.periods,
            invokingPeriod: self.model.selection.invokingPeriod,
            restorationToken: self.model.selection.overviewRestoration
        ) { period, controlFrame in
            #if DEBUG
                OpeningProbe.shared.statisticsPresented()
            #endif
            self.openStatistics(for: period, controlFrame: controlFrame)
        }
        .id("overview-periods")
        .padding(.vertical, DashboardMetrics.sectionPadding)
    }

    var footer: some View {
        HStack {
            Button("Settings…") {
                self.onDismiss()
                self.onOpenSettings()
            }
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        .padding(.horizontal, DashboardMetrics.horizontalPadding)
        .padding(.vertical, DashboardMetrics.footerPadding)
        .dashboardLayoutFrame("footer-actions")
    }

    var scrollAreaBackground: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { self.reportScrollArea(proxy) }
                .onChange(of: proxy.frame(in: .global)) { self.reportScrollArea(proxy) }
                .onDisappear { self.reportScrollAreaRemoval() }
        }
    }
}
