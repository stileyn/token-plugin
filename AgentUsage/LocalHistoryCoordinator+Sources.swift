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
}
