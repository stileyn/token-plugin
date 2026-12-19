import Foundation

final class LocalHistoryStoreAccess {
    private struct Resolution {
        let store: LocalHistoryStore
        let url: URL
        let stale: Bool
        let index: Int
    }

    private(set) var roots: [URL] = []
    private(set) var owners: [URL: [LocalHistoryStoreKey]] = [:]
    private(set) var renewed: [UUID: LocalHistoryStore] = [:]
    private(set) var failed: [LocalHistoryStoreKey: String] = [:]
    private let kind: LocalHistorySource
    private let budget: CodexReadBudget
    private let metadata = LocalDiscoveryMetadata()
    private var allowed: Set<String> = []
    private var accessing: [URL] = []
    private var locations: [LocalDiscoveryIdentity: URL] = [:]
    private var originals: [LocalHistoryStoreKey: URL] = [:]
    private var choices: [LocalDiscoveryIdentity: LocalHistoryStore] = [:]
    private var grouped: [LocalDiscoveryIdentity: [LocalHistoryStoreKey]] = [:]
    private var order: [LocalDiscoveryIdentity] = []
    private var disabled: Set<LocalDiscoveryIdentity> = []

    init(
        stores: [LocalHistoryStore],
        kind: LocalHistorySource,
        limits: CodexReadLimits,
        additional: [URL]
    ) throws {
        self.kind = kind
        self.budget = try CodexReadBudget(limits: limits)
        do {
            let resolved = try self.resolve(stores)
            self.allowed = Set(
                (resolved.map(\.url) + additional).map { url in
                    url.resolvingSymlinksInPath().standardizedFileURL.path
                }
            )
            for entry in resolved {
                do { try self.collect(entry) } catch CodexReadError.limitExceeded {
                    throw CodexReadError.limitExceeded
                } catch {
                    try self.budget.check()
                    if entry.store.isEnabled {
                        let key = LocalHistoryStoreKey(kind: kind, id: entry.store.id)
                        self.failed[key] =
                            "\(kind.rawValue) store \(entry.index + 1) history unavailable"
                    }
                }
            }
            self.finishGroups()
        } catch {
            self.close()
            throw error
        }
    }

    static func resolveBookmark(_ data: Data) throws -> (url: URL, stale: Bool) {
        var stale = false
        let url = try URL(
            resolvingBookmarkData: data,
            options: [.withoutUI, .withoutMounting],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        )
        return (url.resolvingSymlinksInPath().standardizedFileURL, stale)
    }

    static func selection(
        for url: URL,
        kind: LocalHistorySource,
        id: UUID,
        enabled: Bool
    ) throws -> LocalHistoryStore {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let nativeMetadata = LocalDiscoveryMetadata()
        let identity = try nativeMetadata.identity(url, source: kind)
        let bookmark = try url.bookmarkData(
            options: [.minimalBookmark, .withoutImplicitSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        guard try nativeMetadata.identity(url, source: kind) == identity else {
            throw LocalDiscoveryIssue.changed
        }
        return LocalHistoryStore(id: id, bookmark: bookmark, isEnabled: enabled)
    }

    func prepare(_ url: URL) throws -> LocalHistoryStore {
        try self.budget.check()
        let canonical = try self.canonical(url)
        let identity = try self.metadata.identity(canonical, source: self.kind)
        if let existing = self.choices[identity] {
            let key = LocalHistoryStoreKey(kind: self.kind, id: existing.id)
            guard self.originals[key] != canonical else {
                return existing
            }
            return try Self.selection(
                for: canonical,
                kind: self.kind,
                id: existing.id,
                enabled: existing.isEnabled
            )
        }
        return try Self.selection(for: canonical, kind: self.kind, id: UUID(), enabled: true)
    }

    private func resolve(_ stores: [LocalHistoryStore]) throws -> [Resolution] {
        var resolved: [Resolution] = []
        for (index, store) in stores.enumerated() {
            try self.budget.consumeFile()
            do {
                let result = try Self.resolveBookmark(store.bookmark)
                resolved.append(
                    Resolution(store: store, url: result.url, stale: result.stale, index: index)
                )
            } catch {
                try self.budget.check()
                if store.isEnabled {
                    let key = LocalHistoryStoreKey(kind: self.kind, id: store.id)
                    self.failed[key] =
                        "\(self.kind.rawValue) store \(index + 1) history unavailable"
                }
            }
        }
        return resolved
    }

    private func canonical(_ url: URL) throws -> URL {
        let normalized = url.resolvingSymlinksInPath().standardizedFileURL
        let location = LocalDiscoveryLocation(source: self.kind, label: "", url: normalized)
        let found = try self.metadata.candidate(
            location,
            allowed: self.allowed,
            budget: self.budget
        )
        return found?.url ?? normalized
    }

    private func collect(_ entry: Resolution) throws {
        try self.budget.check()
        if entry.store.isEnabled, entry.url.startAccessingSecurityScopedResource() {
            self.accessing.append(entry.url)
        }
        let url = try self.canonical(entry.url)
        let identity = try self.metadata.identity(url, source: self.kind)
        let key = LocalHistoryStoreKey(kind: self.kind, id: entry.store.id)
        self.originals[key] = entry.url
        self.locations[identity] = url
        if self.choices[identity] == nil || !entry.store.isEnabled {
            self.choices[identity] = entry.store
        }
        guard entry.store.isEnabled else {
            self.disabled.insert(identity)
            return
        }
        if self.grouped[identity] == nil { self.order.append(identity) }
        self.grouped[identity, default: []].append(key)
        if entry.stale || entry.url != url {
            self.renewed[entry.store.id] = try Self.selection(
                for: url,
                kind: self.kind,
                id: entry.store.id,
                enabled: true
            )
        }
    }

    private func finishGroups() {
        for identity in self.order {
            guard let url = self.locations[identity] else { continue }
            let keys = self.grouped[identity] ?? []
            if self.disabled.contains(identity) {
                for key in keys {
                    self.failed[key] = "\(self.kind.rawValue) alias consent conflicts"
                }
            } else {
                self.roots.append(url)
                self.owners[url] = keys
            }
        }
    }

    private func close() {
        for url in self.accessing { url.stopAccessingSecurityScopedResource() }
        self.accessing.removeAll()
    }

    deinit { self.close() }
}
