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
        let hadIssue = self.aliasIssue != nil
        self.preferences.resetProviderAliases()
        self.aliasIssue = nil
        guard !self.aliases.isEmpty else {
            return hadIssue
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
    static let duplicateSelectionMessage =
        "This store is already added. Change its consent explicitly below."

    var hasEnabledSource: Bool {
        self.readableSources.values.contains { $0.stores.contains(where: \.isEnabled) }
    }

    var remainingUnavailableReason: String? {
        let reasons = Set(self.storeIssues.values).union(self.blockedSources.values)
        return reasons.isEmpty ? nil : reasons.sorted().joined(separator: ", ")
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
        try self.updateAliases(
            .save(LocalProviderAliasSave(identifier: identifier, provider: provider))
        )
    }

    @discardableResult
    func removeProviderAlias(identifier: String) throws -> Task<Void, Never>? {
        try self.updateAliases(.remove(identifier: identifier))
    }

    @discardableResult
    func resetProviderAliases() -> Task<Void, Never>? {
        try? self.updateAliases(.reset)
    }

    func reconcileBlockedGaps(_ history: LocalHistorySnapshot) -> LocalHistorySnapshot {
        let blockedReasons = Set(
            LocalHistorySource.allCases.map(LocalSourcePreferences.blockedReason)
        )
        let current = Set(self.blockedSources.values)
        return
            history
            .removingSourceGaps(blockedReasons.subtracting(current))
            .includingSourceGaps(current)
    }

    func projectCurrentMapping(
        _ batch: LocalHistoryReadBatch,
        token: UUID
    ) async throws -> LocalHistoryPeriods? {
        while true {
            let mapping = self.providerMapping
            let mappingToken = self.mappingRevision
            let issuesToken = self.issuesRevision
            let periods = try await LocalHistoryPeriods.project(
                self.reconcileBlockedGaps(batch.history),
                sources: batch.stores,
                reader: self.reader,
                mapping: mapping
            ) { self.currentContext }
            guard self.isCurrent(token) else {
                return nil
            }
            if self.mappingRevision == mappingToken, self.issuesRevision == issuesToken {
                return periods
            }
        }
    }

    func requireCurrent(_ token: UUID) throws {
        if !self.isCurrent(token) { throw CancellationError() }
    }

    func updateUnavailableAfterReset() {
        guard let reason = self.remainingUnavailableReason else {
            return
        }
        self.fail(reason: reason)
    }
}
