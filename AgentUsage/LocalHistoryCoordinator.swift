import Foundation

@MainActor
final class LocalHistoryCoordinator: ObservableObject {
    private static let unavailableMessage =
        "Local history unavailable. Check the selected sources or Refresh."
    static let setupMessage =
        "Add local OpenCode databases, Codex homes or Kimi Code homes in Settings"
    @Published private(set) var snapshot: DashboardSnapshot
    @Published private(set) var isRefreshing = false
    @Published private(set) var status: String
    private var state: LocalHistorySourceState
    let reader: LocalHistoryReader
    private let context: @MainActor () -> (calendar: Calendar, now: Date)
    private var operation = UUID()
    private var task: Task<Void, Never>?
    private var cacheBarrier: Task<Void, Never>?
    private var cached: LocalHistorySnapshot?
    var freshness: LocalHistoryFreshness
    var visibleTask: Task<Void, Never>?

    var sources: [LocalHistorySource: LocalSourceList] { self.state.sources }
    var blockedSources: [LocalHistorySource: String] { self.state.blockedSources }
    var sourceSummaries: [LocalHistoryStoreKey: LocalSourceSummary] { self.state.summaries }
    var storeIssues: [LocalHistoryStoreKey: String] { self.state.storeIssues }
    var customProviderAliases: [LocalProviderAlias] { self.state.customProviderAliases }
    var providerAliasIssue: String? { self.state.providerAliasIssue }
    var providerMapping: LocalProviderMapping { self.state.providerMapping }
    var mappingRevision: UUID { self.state.mappingRevision }
    var issuesRevision: UUID { self.state.issuesRevision }
    var currentContext: (calendar: Calendar, now: Date) { self.context() }

    init(
        preferences: LocalSourcePreferences,
        reader: LocalHistoryReader,
        policy: LocalHistoryRefreshPolicy,
        now: @escaping () -> Date,
        calendar: @escaping () -> Calendar
    ) {
        precondition(policy.visibleInterval > .zero)
        self.freshness = LocalHistoryFreshness(policy: policy)
        self.state = LocalHistorySourceState(preferences: preferences)
        self.reader = reader
        self.context = { (calendar(), now()) }
        let initial = LocalDashboardPresentation.initial(self.state)
        self.status = initial.reason
        self.snapshot = initial.snapshot
    }

    func isCurrent(_ token: UUID) -> Bool { self.operation == token && !Task.isCancelled }

    private func requireCurrent(_ token: UUID) throws {
        if !self.isCurrent(token) { throw CancellationError() }
    }

    func selectionFailed() { self.status = "Could not add the local source. Try again." }

    func startRead(wake: Bool) -> Task<Void, Never>? {
        let token = self.begin(clear: false)
        self.freshness.startRead(wake: wake)
        self.status = "Refreshing local history…"
        self.isRefreshing = true
        _ = self.calendarChanged()
        self.task = Task { await self.load(token: token) }
        return self.task
    }

    private func load(token: UUID, cached: LocalHistorySnapshot? = nil) async {
        do {
            try self.requireCurrent(token)
            await self.cacheBarrier?.value
            try self.requireCurrent(token)
            var batch = try await self.reader.readSources(
                self.readableSources, cached: cached, gaps: Set(self.blockedSources.values)
            )
            try self.requireCurrent(token)
            batch.history = self.reconcileBlockedGaps(batch.history)
            guard try self.state.accept(batch, cached: cached) else {
                self.fail(reason: batch.history.issues.sorted().joined(separator: ", "))
                return
            }
            self.objectWillChange.send()
            try await self.reader.commitCache(batch.codexCachePlan)
            try self.requireCurrent(token)
            let periods = try await self.projectCurrentMapping(batch, token: token)
            guard let periods else {
                return
            }
            self.state.apply(periods: periods, stores: batch.stores)
            if cached == nil { self.freshness.lastRead = .now }
            self.cached = self.reconcileBlockedGaps(batch.history)
            self.freshness.projectedContext = (periods.calendar, periods.today.rangeEnd)
            self.snapshot = LocalDashboardPresentation.snapshot(periods, locale: .current)
            self.finish()
        } catch is CancellationError { return } catch {
            if self.isCurrent(token) { self.fail(reason: Self.unavailableMessage) }
        }
    }

    private func begin(clear: Bool) -> UUID {
        self.operation = UUID()
        self.task?.cancel()
        self.task = nil
        self.isRefreshing = false
        self.freshness.finish()
        if clear { self.cached = nil }
        return self.operation
    }

    private func finish() {
        self.freshness.finish()
        self.isRefreshing = false
        self.status = LocalDashboardPresentation.status(issues: self.cached?.issues ?? [])
        self.task = nil
    }

    private func finishSelection() {
        let reload = self.cached == nil && self.snapshot.periods.today.status == .loading
        self.finish()
        if reload {
            _ = self.reloadAfterChange()
        } else if self.reprojectCached() == nil {
            _ = self.calendarChanged()
        }
    }

    func fail(reason: String) {
        self.freshness.finish()
        self.isRefreshing = false
        self.task = nil
        self.cached = nil
        self.status = reason
        self.snapshot = LocalDashboardPresentation.unavailable(reason, loading: false)
    }

    func prepare(
        kind: LocalHistorySource,
        selection: @escaping @MainActor () async throws -> LocalHistoryStore
    ) -> Task<Void, Never>? {
        guard self.blockedSources[kind] == nil else {
            return nil
        }
        let token = self.begin(clear: false)
        self.isRefreshing = true
        self.freshness.work = .selection
        _ = self.calendarChanged()
        self.status = "Checking the selected \(kind.rawValue) source…"
        self.task = Task {
            do {
                let selected = try await selection()
                guard self.isCurrent(token) else {
                    return
                }
                if self.selectedStores(kind).contains(selected) {
                    self.finishSelection()
                    self.status = Self.duplicateSelectionMessage
                    self.resumePendingWake()
                } else {
                    let stores = try LocalSourceList.adding(selected, to: self.selectedStores(kind))
                    let key = LocalHistoryStoreKey(kind: kind, id: selected.id)
                    await self.change(stores, key: key)?.value
                }
            } catch {
                guard self.isCurrent(token) else {
                    return
                }
                self.finishSelection()
                self.status = (error as? LocalDiscoveryIssue ?? .unavailable).rawValue
                self.resumePendingWake()
            }
        }
        return self.task
    }

    @discardableResult
    func calendarChanged() -> Task<Void, Never>? {
        guard let cached, self.hasEnabledSource,
            self.snapshot.periods.today.status == .loading
                || self.freshness.needsProjection(self.context())
        else {
            return nil
        }
        let reason = PeriodDataStatus.loading.fallbackText
        self.snapshot = LocalDashboardPresentation.unavailable(reason, loading: true)
        guard !self.isRefreshing else {
            return nil
        }
        return self.startCachedProjection(cached)
    }

    @discardableResult
    func enqueuePurge() -> Task<Void, Never>? {
        let previous = self.cacheBarrier
        let lists = self.readableSources
        self.cacheBarrier = Task { [reader = self.reader] in
            await previous?.value
            try? await reader.purgeCache(lists)
        }
        return self.cacheBarrier
    }

    func change(_ stores: [LocalHistoryStore], key: LocalHistoryStoreKey) -> Task<Void, Never>? {
        guard self.blockedSources[key.kind] == nil else {
            return nil
        }
        _ = self.begin(clear: true)
        do {
            try self.state.change(stores, key: key)
            self.objectWillChange.send()
            self.enqueuePurge()
            return self.reloadAfterChange()
        } catch {
            self.fail(reason: Self.unavailableMessage)
            return nil
        }
    }

    private func reloadAfterChange() -> Task<Void, Never>? {
        let restored = (lists: self.readableSources, blocked: self.blockedSources)
        (self.status, self.snapshot) = LocalDashboardPresentation.initial(restored)
        if !self.hasEnabledSource {
            self.freshness.wakePending = false
            return Task { [cleanup = self.cacheBarrier] in _ = await cleanup?.value }
        }
        return self.refresh()
    }

    func updateAliases(_ change: LocalProviderAliasChange) throws -> Task<Void, Never>? {
        guard try self.state.apply(change) else {
            return nil
        }
        self.objectWillChange.send()
        return self.reprojectCached()
    }

    private func startCachedProjection(_ cached: LocalHistorySnapshot) -> Task<Void, Never>? {
        let token = self.begin(clear: false)
        self.isRefreshing = true
        self.freshness.work = .projecting
        self.task = Task { await self.load(token: token, cached: cached) }
        return self.task
    }

    private func reprojectCached() -> Task<Void, Never>? {
        guard let cached, self.state.needsProjection else {
            return nil
        }
        return self.isRefreshing ? self.task : self.startCachedProjection(cached)
    }

    func shutdown() {
        _ = self.begin(clear: false)
        self.visibleTask?.cancel()
        self.visibleTask = nil
        self.cacheBarrier?.cancel()
        self.cacheBarrier = nil
    }

    func resetBlockedSource(_ kind: LocalHistorySource) -> Bool {
        guard self.state.resetBlockedSource(kind) else {
            return false
        }
        self.objectWillChange.send()
        if let cached {
            self.cached = self.reconcileBlockedGaps(cached)
            _ = self.reprojectCached()
        } else if !self.isRefreshing, !self.hasEnabledSource {
            _ = self.reloadAfterChange()
        }
        return true
    }

    deinit {
        self.task?.cancel()
        self.visibleTask?.cancel()
    }
}
