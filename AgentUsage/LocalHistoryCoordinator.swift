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
    @Published private(set) var isRefreshing = false
    @Published private(set) var status: String
    private let preferences: LocalSourcePreferences
    private let reader: LocalHistoryReader
    private let context: @MainActor () -> (calendar: Calendar, now: Date)
    private var operation = UUID()
    private var task: Task<Void, Never>?
    private var cached: LocalHistorySnapshot?

    var hasEnabledSource: Bool {
        self.readableSources.values.contains { $0.stores.contains(where: \.isEnabled) }
    }

    private var readableSources: [LocalHistorySource: LocalSourceList] {
        self.sources.filter { self.blockedSources[$0.key] == nil }
    }

    convenience init(preferences: LocalSourcePreferences, reader: LocalHistoryReader) {
        self.init(preferences: preferences, reader: reader, now: Date.init) { .current }
    }

    init(
        preferences: LocalSourcePreferences,
        reader: LocalHistoryReader,
        now: @escaping () -> Date,
        calendar: @escaping () -> Calendar
    ) {
        self.preferences = preferences
        self.reader = reader
        self.context = { (calendar(), now()) }
        let restored = preferences.restore()
        let initial = LocalDashboardPresentation.initial(restored)
        self.sources = restored.lists
        self.blockedSources = restored.blocked
        self.status = initial.reason
        self.snapshot = initial.snapshot
    }

    func selectedStores(_ kind: LocalHistorySource) -> [LocalHistoryStore] {
        self.sources[kind]?.stores ?? []
    }

    func selectionFailed() { self.status = "Could not add the local source. Try again." }

    @discardableResult
    func add(_ url: URL, kind: LocalHistorySource) -> Task<Void, Never>? {
        let stores = self.selectedStores(kind)
        return self.prepare(kind: kind) {
            try await self.reader.prepare(url, kind: kind, stores: stores)
        }
    }

    @discardableResult
    func use(
        _ candidate: LocalDiscoveryCandidate,
        discovery: LocalSourceDiscovery
    ) -> Task<Void, Never>? {
        let stores = self.selectedStores(candidate.source)
        return self.prepare(kind: candidate.source) {
            try await self.reader.prepare(candidate, discovery: discovery, stores: stores)
        }
    }

    func locations() async throws -> (
        locations: [LocalHistoryStoreKey: URL], issues: Set<LocalDiscoveryIssue>
    ) {
        try await self.reader.locations(self.readableSources)
    }

    @discardableResult
    func setEnabled(_ enabled: Bool, key: LocalHistoryStoreKey) -> Task<Void, Never>? {
        guard let list = self.sources[key.kind],
            let updated = try? list.settingEnabled(enabled, id: key.id)
        else { return nil }
        return self.change(updated.stores, key: key)
    }

    @discardableResult
    func remove(key: LocalHistoryStoreKey) -> Task<Void, Never>? {
        let stores = self.selectedStores(key.kind)
        guard stores.contains(where: { $0.id == key.id }) else {
            return nil
        }
        return self.change(stores.filter { $0.id != key.id }, key: key)
    }

    private func change(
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
            return self.reloadAfterChange()
        } catch {
            self.fail(reason: Self.unavailableMessage)
            return nil
        }
    }

    @discardableResult
    func refresh() -> Task<Void, Never>? {
        guard !self.isRefreshing, self.hasEnabledSource else {
            return nil
        }
        let token = self.begin(clear: false)
        self.status = "Refreshing local history…"
        self.isRefreshing = true
        self.task = Task { await self.load(token: token) }
        return self.task
    }

    @discardableResult
    func calendarChanged() -> Task<Void, Never>? {
        guard !self.isRefreshing, let cached, self.hasEnabledSource else {
            return nil
        }
        let token = self.begin(clear: false)
        self.isRefreshing = true
        self.task = Task { await self.load(token: token, cached: cached) }
        return self.task
    }

    private func reloadAfterChange() -> Task<Void, Never>? {
        let loading = self.hasEnabledSource
        self.status = loading ? "Loading local history…" : "Local history is disabled"
        if self.sources.values.allSatisfy(\.stores.isEmpty) { self.status = Self.setupMessage }
        self.snapshot = LocalDashboardPresentation.unavailable(self.status, loading: loading)
        return loading ? self.refresh() : nil
    }

    private func load(token: UUID, cached: LocalHistorySnapshot? = nil) async {
        guard self.operation == token, !Task.isCancelled else {
            return
        }
        do {
            let batch = try await self.reader.readSources(
                self.readableSources,
                cached: cached,
                gaps: Set(self.blockedSources.values)
            )
            guard self.operation == token, !Task.isCancelled else {
                return
            }
            guard try self.accept(batch, cached: cached) else {
                return
            }
            let periods = try await LocalHistoryPeriods.project(
                batch.history,
                sources: batch.stores,
                reader: self.reader,
                current: self.context
            )
            guard self.operation == token, !Task.isCancelled else {
                return
            }
            for key in batch.stores.keys where periods.sourceSummaries[key] == nil {
                self.sourceSummaries[key]?.isStale = true
            }
            self.sourceSummaries.merge(periods.sourceSummaries) { _, fresh in fresh }
            self.cached = batch.history
            self.snapshot = LocalDashboardPresentation.snapshot(periods)
            self.finish()
        } catch {
            guard self.operation == token, !Task.isCancelled else {
                return
            }
            self.fail(reason: Self.unavailableMessage)
        }
    }

    private func begin(clear: Bool) -> UUID {
        self.operation = UUID()
        self.task?.cancel()
        self.task = nil
        self.isRefreshing = false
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
        self.isRefreshing = false
        self.status = LocalDashboardPresentation.status(issues: self.cached?.issues ?? [])
        self.task = nil
    }

    private func fail(reason: String) {
        self.isRefreshing = false
        self.task = nil
        self.cached = nil
        self.status = reason
        self.snapshot = LocalDashboardPresentation.unavailable(reason, loading: false)
    }

    private func prepare(
        kind: LocalHistorySource,
        selection: @escaping @MainActor () async throws -> LocalHistoryStore
    ) -> Task<Void, Never>? {
        guard self.blockedSources[kind] == nil else {
            return nil
        }
        let token = self.begin(clear: false)
        self.isRefreshing = true
        self.status = "Checking the selected \(kind.rawValue) source…"
        self.task = Task {
            do {
                let selected = try await selection()
                guard self.operation == token, !Task.isCancelled else {
                    return
                }
                if self.selectedStores(kind).contains(selected) {
                    self.finish()
                    if self.cached == nil { _ = self.reloadAfterChange() }
                    self.status =
                        "This store is already added. Change its consent explicitly below."
                } else {
                    let stores = try LocalSourceList.adding(selected, to: self.selectedStores(kind))
                    let key = LocalHistoryStoreKey(kind: kind, id: selected.id)
                    await self.change(stores, key: key)?.value
                }
            } catch {
                guard self.operation == token, !Task.isCancelled else {
                    return
                }
                self.finish()
                self.status = (error as? LocalDiscoveryIssue ?? .unavailable).rawValue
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

    deinit { self.task?.cancel() }
}
