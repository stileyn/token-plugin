import Foundation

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
