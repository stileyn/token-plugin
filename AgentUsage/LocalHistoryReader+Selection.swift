import Foundation

extension LocalHistoryReader {
    func prepare(
        _ url: URL,
        kind: LocalHistorySource,
        stores: [LocalHistoryStore]
    ) throws -> LocalHistoryStore {
        let access = try LocalHistoryStoreAccess(
            stores: stores,
            kind: kind,
            limits: self.codexLimits,
            additional: [url]
        )
        return try access.prepare(url)
    }

    func prepare(
        _ candidate: LocalDiscoveryCandidate,
        discovery: LocalSourceDiscovery,
        stores: [LocalHistoryStore]
    ) async throws -> LocalHistoryStore {
        let url = try await discovery.revalidate(candidate, limits: self.codexLimits)
        try Task.checkCancellation()
        let choice = try self.prepare(url, kind: candidate.source, stores: stores)
        _ = try await discovery.revalidate(candidate, limits: self.codexLimits)
        try Task.checkCancellation()
        return choice
    }

    func locations(
        _ lists: [LocalHistorySource: LocalSourceList]
    ) throws -> (locations: [LocalHistoryStoreKey: URL], issues: Set<LocalDiscoveryIssue>) {
        let budget = try CodexReadBudget(limits: self.codexLimits)
        var locations: [LocalHistoryStoreKey: URL] = [:]
        var issues: Set<LocalDiscoveryIssue> = []
        for kind in LocalHistorySource.allCases {
            for store in lists[kind]?.stores ?? [] {
                try budget.consumeFile()
                do {
                    let result = try LocalHistoryStoreAccess.resolveBookmark(store.bookmark)
                    locations[LocalHistoryStoreKey(kind: kind, id: store.id)] = result.url
                } catch { issues.insert(.unavailable) }
            }
        }
        return (locations, issues)
    }
}
