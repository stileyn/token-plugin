import Foundation

struct LocalSourceSummary: Sendable {
    let lastSuccessfulAt: Date
    let tokens: Int64
    let isLowerBound: Bool
    var isStale: Bool
}

@MainActor
final class LocalHistoryCoordinator: ObservableObject {
    private static let unavailableMessage =
        "Local history unavailable. Check the selected sources or Refresh."
    static let setupMessage =
        "Add local OpenCode databases, Codex homes or Kimi Code homes in Settings"
    @Published private(set) var snapshot: DashboardSnapshot
    @Published private(set) var sources: [LocalHistorySource: LocalSourceList]
    @Published private(set) var blockedSources: [LocalHistorySource: String] = [:]
    @Published private(set) var sourceSummaries: [LocalHistoryStoreKey: LocalSourceSummary] = [:]
    @Published private(set) var storeIssues: [LocalHistoryStoreKey: String] = [:]
    @Published private(set) var customProviderAliases: [LocalProviderAlias] = []
    @Published private(set) var providerAliasIssue: String?
    @Published private(set) var isRefreshing = false
    @Published private(set) var status: String
    private let preferences: LocalSourcePreferences
    private var providerMapping = LocalProviderMapping(customAliases: [:])
    private var mappingRevision = UUID()
    let reader: LocalHistoryReader
    private let context: @MainActor () -> (calendar: Calendar, now: Date)
    private var operation = UUID()
    private var task: Task<Void, Never>?
    private var cacheBarrier: Task<Void, Never>?
    private var cached: LocalHistorySnapshot?
    var freshness: LocalHistoryFreshness
    var visibleTask: Task<Void, Never>?

    init(
        preferences: LocalSourcePreferences,
        reader: LocalHistoryReader,
        policy: LocalHistoryRefreshPolicy,
        now: @escaping () -> Date,
        calendar: @escaping () -> Calendar
    ) {
        precondition(policy.visibleInterval > .zero)
        self.freshness = LocalHistoryFreshness(policy: policy)
        self.preferences = preferences
        self.reader = reader
        self.context = { (calendar(), now()) }
        let restored = preferences.restore()
        let initial = LocalDashboardPresentation.initial(restored)
        self.sources = restored.lists
        self.blockedSources = restored.blocked
        self.status = initial.reason
        self.snapshot = initial.snapshot
        do {
            let record = try preferences.loadProviderAliases()
            let aliases = record?.aliases ?? []
            self.providerMapping = LocalProviderMapping(aliases: aliases)
            self.customProviderAliases = aliases
        } catch {
            self.providerAliasIssue =
                "Saved provider aliases could not be decoded and were left unchanged."
        }
    }

    func selectionFailed() { self.status = "Could not add the local source. Try again." }

    @discardableResult
    func resetBlockedSource(_ kind: LocalHistorySource) -> Bool {
        guard self.blockedSources[kind] != nil else {
            return false
        }
        self.preferences.resetSource(kind)
        self.blockedSources.removeValue(forKey: kind)
        self.sources.removeValue(forKey: kind)
        if self.cached == nil, !self.isRefreshing, !self.hasEnabledSource {
            let restored = (lists: self.readableSources, blocked: self.blockedSources)
            let initial = LocalDashboardPresentation.initial(restored)
            self.status = initial.reason
            self.snapshot = initial.snapshot
        }
        return true
    }

    @discardableResult
    func saveProviderAlias(
        identifier: String,
        provider: LocalProvider
    ) throws -> Task<Void, Never>? {
        guard self.providerAliasIssue == nil else {
            throw LocalProviderAliasError.invalidStorage
        }
        let alias = try LocalProviderAlias(identifier: identifier, provider: provider)
        var aliases = self.customProviderAliases.filter { $0.identifier != alias.identifier }
        aliases.append(alias)
        let record = try LocalProviderAliasRecord(aliases: aliases)
        let changed = try self.preferences.saveProviderAliases(record)
        guard changed else {
            return nil
        }
        self.applyProviderAliases(record.aliases)
        return self.reapplyProviderAliasMapping()
    }

    @discardableResult
    func removeProviderAlias(identifier: String) throws -> Task<Void, Never>? {
        guard self.providerAliasIssue == nil else {
            throw LocalProviderAliasError.invalidStorage
        }
        guard
            let index = self.customProviderAliases.firstIndex(where: { $0.identifier == identifier }
            )
        else {
            return nil
        }
        var aliases = self.customProviderAliases
        aliases.remove(at: index)
        let record = try LocalProviderAliasRecord(aliases: aliases)
        let changed = try self.preferences.saveProviderAliases(record)
        guard changed else {
            return nil
        }
        self.applyProviderAliases(record.aliases)
        return self.reapplyProviderAliasMapping()
    }

    @discardableResult
    func resetProviderAliases() -> Task<Void, Never>? {
        self.preferences.resetProviderAliases()
        self.providerAliasIssue = nil
        guard !self.customProviderAliases.isEmpty else {
            return nil
        }
        self.applyProviderAliases([])
        return self.reapplyProviderAliasMapping()
    }

    private func applyProviderAliases(_ aliases: [LocalProviderAlias]) {
        self.customProviderAliases = aliases
        self.providerMapping = LocalProviderMapping(aliases: aliases)
        self.mappingRevision = UUID()
    }

    private func reapplyProviderAliasMapping() -> Task<Void, Never>? {
        guard let cached else {
            return nil
        }
        if self.isRefreshing {
            return self.task
        }
        let token = self.begin(clear: false)
        self.isRefreshing = true
        self.freshness.work = .projecting
        self.task = Task { await self.load(token: token, cached: cached) }
        return self.task
    }

    func change(
        _ stores: [LocalHistoryStore],
        key: LocalHistoryStoreKey
    ) -> Task<Void, Never>? {
        guard self.blockedSources[key.kind] == nil else {
            return nil
        }
        _ = self.begin(clear: true)
        do {
            try self.persist(LocalSourceList(stores: stores, isLegacy: false), kind: key.kind)
            self.sourceSummaries.removeValue(forKey: key)
            self.storeIssues.removeValue(forKey: key)
            self.enqueuePurge()
            return self.reloadAfterChange()
        } catch {
            self.fail(reason: Self.unavailableMessage)
            return nil
        }
    }

    func startRead(wake: Bool) -> Task<Void, Never>? {
        let token = self.begin(clear: false)
        self.freshness.startRead(wake: wake)
        self.status = "Refreshing local history…"
        self.isRefreshing = true
        _ = self.calendarChanged()
        self.task = Task { await self.load(token: token) }
        return self.task
    }

    private func reloadAfterChange() -> Task<Void, Never>? {
        let restored = (lists: self.readableSources, blocked: self.blockedSources)
        (self.status, self.snapshot) = LocalDashboardPresentation.initial(restored)
        if self.hasEnabledSource {
            return self.refresh()
        }
        self.freshness.wakePending = false
        let cleanup = self.cacheBarrier
        return Task { _ = await cleanup?.value }
    }

    private func load(token: UUID, cached: LocalHistorySnapshot? = nil) async {
        guard self.operation == token, !Task.isCancelled else {
            return
        }
        do {
            await self.cacheBarrier?.value
            guard self.operation == token, !Task.isCancelled else {
                return
            }
            let batch = try await self.reader.readSources(
                self.readableSources, cached: cached, gaps: Set(self.blockedSources.values)
            )
            guard self.operation == token, !Task.isCancelled else {
                return
            }
            guard try self.accept(batch, cached: cached) else {
                return
            }
            try await self.reader.commitCache(batch.codexCachePlan)
            guard self.operation == token, !Task.isCancelled else {
                return
            }
            let periods = try await self.projectCurrentMapping(batch, token: token)
            guard let periods else {
                return
            }
            for key in batch.stores.keys where periods.sourceSummaries[key] == nil {
                self.sourceSummaries[key]?.isStale = true
            }
            self.sourceSummaries.merge(periods.sourceSummaries) { _, fresh in fresh }
            if cached == nil { self.freshness.lastRead = .now }
            self.cached = batch.history
            self.freshness.projectedContext = (periods.calendar, periods.today.rangeEnd)
            self.snapshot = LocalDashboardPresentation.snapshot(periods, locale: .current)
            self.finish()
        } catch {
            guard self.operation == token, !Task.isCancelled else {
                return
            }
            self.fail(reason: Self.unavailableMessage)
        }
    }

    private func projectCurrentMapping(
        _ batch: LocalHistoryReadBatch,
        token: UUID
    ) async throws -> LocalHistoryPeriods? {
        while true {
            let mapping = self.providerMapping
            let revision = self.mappingRevision
            let periods = try await LocalHistoryPeriods.project(
                batch.history,
                sources: batch.stores,
                reader: self.reader,
                mapping: mapping,
                current: self.context
            )
            guard self.operation == token, !Task.isCancelled else {
                return nil
            }
            if self.mappingRevision == revision {
                return periods
            }
        }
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

    private func begin(clear: Bool) -> UUID {
        self.operation = UUID()
        self.task?.cancel()
        self.task = nil
        self.isRefreshing = false
        self.freshness.finish()
        if clear { self.cached = nil }
        return self.operation
    }

    private func persist(_ list: LocalSourceList, kind: LocalHistorySource) throws {
        do {
            try self.preferences.saveList(list, source: kind)
            if self.sources[kind] != list { self.sources[kind] = list }
        } catch {
            self.blockedSources[kind] =
                "Saved \(kind.rawValue) source settings could not be decoded"
            throw error
        }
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
        if reload { _ = self.reloadAfterChange() } else { _ = self.calendarChanged() }
    }

    private func fail(reason: String) {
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
                guard self.operation == token, !Task.isCancelled else {
                    return
                }
                if self.selectedStores(kind).contains(selected) {
                    self.finishSelection()
                    self.status =
                        "This store is already added. Change its consent explicitly below."
                    self.resumePendingWake()
                } else {
                    let stores = try LocalSourceList.adding(selected, to: self.selectedStores(kind))
                    let key = LocalHistoryStoreKey(kind: kind, id: selected.id)
                    await self.change(stores, key: key)?.value
                }
            } catch {
                guard self.operation == token, !Task.isCancelled else {
                    return
                }
                self.finishSelection()
                self.status = (error as? LocalDiscoveryIssue ?? .unavailable).rawValue
                self.resumePendingWake()
            }
        }
        return self.task
    }

    private func accept(
        _ batch: LocalHistoryReadBatch,
        cached: LocalHistorySnapshot?
    ) throws -> Bool {
        for (kind, list) in batch.selections {
            try self.persist(list, kind: kind)
        }
        for key in batch.failed.keys { self.sourceSummaries[key]?.isStale = true }
        if cached == nil { self.storeIssues = batch.storeIssues }
        guard cached != nil || !batch.stores.isEmpty else {
            self.fail(reason: batch.history.issues.sorted().joined(separator: ", "))
            return false
        }
        return true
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
        let token = self.begin(clear: false)
        self.isRefreshing = true
        self.freshness.work = .projecting
        self.task = Task { await self.load(token: token, cached: cached) }
        return self.task
    }

    deinit {
        self.task?.cancel()
        self.visibleTask?.cancel()
    }
}
