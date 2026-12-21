import Foundation

@MainActor
struct LocalHistorySourceState {
    private let preferences: LocalSourcePreferences
    private var lists: [LocalHistorySource: LocalSourceList]
    private var blocked: [LocalHistorySource: String]
    private var aliases: [LocalProviderAlias]
    private var aliasIssue: String?
    private var mapping = LocalProviderMapping(customAliases: [:])
    private var mappingToken = UUID()
    private var issuesToken = UUID()
    private var projectedMapping: UUID?
    private var projectedIssues: UUID?
    private var summaryValues: [LocalHistoryStoreKey: LocalSourceSummary] = [:]
    private var issues: [LocalHistoryStoreKey: String] = [:]

    var sources: [LocalHistorySource: LocalSourceList] { self.lists }
    var blockedSources: [LocalHistorySource: String] { self.blocked }
    var customProviderAliases: [LocalProviderAlias] { self.aliases }
    var providerAliasIssue: String? { self.aliasIssue }
    var providerMapping: LocalProviderMapping { self.mapping }
    var mappingRevision: UUID { self.mappingToken }
    var issuesRevision: UUID { self.issuesToken }
    var summaries: [LocalHistoryStoreKey: LocalSourceSummary] { self.summaryValues }
    var storeIssues: [LocalHistoryStoreKey: String] { self.issues }
    var needsProjection: Bool {
        self.projectedMapping != self.mappingToken || self.projectedIssues != self.issuesToken
    }

    init(preferences: LocalSourcePreferences) {
        self.preferences = preferences
        let restored = preferences.restore()
        self.lists = restored.lists
        self.blocked = restored.blocked
        self.aliases = []
        do {
            let loaded = try preferences.loadProviderAliases()?.aliases ?? []
            self.mapping = LocalProviderMapping(aliases: loaded)
            self.aliases = loaded
        } catch {
            self.aliasIssue =
                "Saved provider aliases could not be decoded and were left unchanged."
        }
    }

    @discardableResult
    mutating func persist(_ list: LocalSourceList, kind: LocalHistorySource) throws -> Bool {
        do {
            try self.preferences.saveList(list, source: kind)
            guard self.lists[kind] != list else {
                return false
            }
            self.lists[kind] = list
            return true
        } catch {
            self.blocked[kind] = LocalSourcePreferences.blockedReason(for: kind)
            self.issuesToken = UUID()
            throw error
        }
    }

    mutating func resetBlockedSource(_ kind: LocalHistorySource) -> Bool {
        guard self.blocked[kind] != nil else {
            return false
        }
        self.preferences.resetSource(kind)
        self.blocked.removeValue(forKey: kind)
        self.lists.removeValue(forKey: kind)
        self.issuesToken = UUID()
        return true
    }

    @discardableResult
    private mutating func saveAlias(identifier: String, provider: LocalProvider) throws -> Bool {
        guard self.aliasIssue == nil else {
            throw LocalProviderAliasError.invalidStorage
        }
        let record = try LocalProviderAliasRecord(aliases: self.aliases).saving(
            identifier: identifier,
            provider: provider
        )
        return try self.commitAlias(record)
    }

    @discardableResult
    private mutating func removeAlias(identifier: String) throws -> Bool {
        guard self.aliasIssue == nil else {
            throw LocalProviderAliasError.invalidStorage
        }
        guard
            let record = try LocalProviderAliasRecord(aliases: self.aliases).removing(
                identifier: identifier
            )
        else {
            return false
        }
        return try self.commitAlias(record)
    }

    @discardableResult
    private mutating func resetAliases() -> Bool {
        self.preferences.resetProviderAliases()
        self.aliasIssue = nil
        guard !self.aliases.isEmpty else {
            return false
        }
        self.applyAliases([])
        return true
    }

    @discardableResult
    mutating func apply(_ change: LocalProviderAliasChange) throws -> Bool {
        switch change {
        case .save(let payload):
            return try self.saveAlias(
                identifier: payload.identifier, provider: payload.provider
            )

        case .remove(let identifier):
            return try self.removeAlias(identifier: identifier)

        case .reset:
            return self.resetAliases()
        }
    }

    private mutating func commitAlias(_ record: LocalProviderAliasRecord) throws -> Bool {
        guard try self.preferences.saveProviderAliases(record) else {
            return false
        }
        self.applyAliases(record.aliases)
        return true
    }

    private mutating func applyAliases(_ aliases: [LocalProviderAlias]) {
        self.aliases = aliases
        self.mapping = LocalProviderMapping(aliases: aliases)
        self.mappingToken = UUID()
    }

    mutating func remove(_ key: LocalHistoryStoreKey) {
        self.summaryValues.removeValue(forKey: key)
        self.issues.removeValue(forKey: key)
    }

    mutating func markFailed(_ keys: Dictionary<LocalHistoryStoreKey, String>.Keys) {
        for key in keys {
            self.summaryValues[key]?.isStale = true
        }
    }

    mutating func setIssues(_ values: [LocalHistoryStoreKey: String]) {
        self.issues = values
    }

    mutating func accept(
        _ batch: LocalHistoryReadBatch,
        cached: LocalHistorySnapshot?
    ) throws -> Bool {
        for (kind, list) in batch.selections { try self.persist(list, kind: kind) }
        self.markFailed(batch.failed.keys)
        if cached == nil { self.setIssues(batch.storeIssues) }
        return cached != nil || !batch.stores.isEmpty
    }

    mutating func change(_ stores: [LocalHistoryStore], key: LocalHistoryStoreKey) throws {
        try self.persist(LocalSourceList(stores: stores, isLegacy: false), kind: key.kind)
        self.remove(key)
    }

    mutating func markProjected() {
        self.projectedMapping = self.mappingToken
        self.projectedIssues = self.issuesToken
    }

    mutating func apply(
        periods: LocalHistoryPeriods,
        stores: [LocalHistoryStoreKey: LocalHistorySnapshot]
    ) {
        for key in stores.keys where periods.sourceSummaries[key] == nil {
            self.summaryValues[key]?.isStale = true
        }
        self.summaryValues.merge(periods.sourceSummaries) { _, fresh in fresh }
        self.markProjected()
    }
}

extension LocalHistoryCoordinator {
    var hasEnabledSource: Bool {
        self.readableSources.values.contains { $0.stores.contains(where: \.isEnabled) }
    }

    var readableSources: [LocalHistorySource: LocalSourceList] {
        self.sources.filter { self.blockedSources[$0.key] == nil }
    }

    convenience init(preferences: LocalSourcePreferences, reader: LocalHistoryReader) {
        self.init(
            preferences: preferences,
            reader: reader,
            policy: .standard,
            now: Date.init
        ) { .current }
    }

    @discardableResult
    func start() -> Task<Void, Never>? {
        guard self.hasEnabledSource else {
            let cleanup = self.enqueuePurge()
            return Task { _ = await cleanup?.value }
        }
        return self.refresh()
    }

    func selectedStores(_ kind: LocalHistorySource) -> [LocalHistoryStore] {
        self.sources[kind]?.stores ?? []
    }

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

    func locations() async throws -> (
        locations: [LocalHistoryStoreKey: URL], issues: Set<LocalDiscoveryIssue>
    ) {
        try await self.reader.locations(self.readableSources)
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
        let index = self.customProviderAliases.firstIndex { $0.identifier == identifier }
        guard let index else {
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
        self.task = Task { await self.reloadCached(token: token, cached: cached) }
        return self.task
    }

    func shutdown() {
        self.operation = UUID()
        self.task?.cancel()
        self.task = nil
        self.visibleTask?.cancel()
        self.visibleTask = nil
        self.cacheBarrier?.cancel()
        self.cacheBarrier = nil
        self.isRefreshing = false
        self.freshness.finish()
    }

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

    func reloadAfterChange() -> Task<Void, Never>? {
        let restored = (lists: self.readableSources, blocked: self.blockedSources)
        (self.status, self.snapshot) = LocalDashboardPresentation.initial(restored)
        if self.hasEnabledSource {
            return self.refresh()
        }
        self.freshness.wakePending = false
        let cleanup = self.cacheBarrier
        return Task { _ = await cleanup?.value }
    }

    func persist(_ list: LocalSourceList, kind: LocalHistorySource) throws {
        do {
            try self.preferences.saveList(list, source: kind)
            if self.sources[kind] != list { self.sources[kind] = list }
        } catch {
            self.blockedSources[kind] =
                "Saved \(kind.rawValue) source settings could not be decoded"
            throw error
        }
    }
}
