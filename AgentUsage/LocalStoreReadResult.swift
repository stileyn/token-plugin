import Foundation

struct LocalStoreReadResult: Sendable {
    let history: LocalHistorySnapshot
    let coverageIssues: Set<String>
    let stores: [URL: LocalHistorySnapshot]
    let failed: [URL: String]

    init(
        resolved: LocalHistorySnapshot,
        members: [URL: Set<LocalResponseIdentity>],
        issues: [URL: Set<String>],
        failed: [URL: String],
        check: () throws -> Void
    ) throws {
        var owners: [LocalResponseIdentity: Set<URL>] = [:]
        for (url, identities) in members {
            for identity in identities {
                try check()
                owners[identity, default: []].insert(url)
            }
        }
        var records: [URL: [LocalUsageRecord]] = [:]
        for record in resolved.records {
            try check()
            for owner in owners[record.identity] ?? [] {
                records[owner, default: []].append(record)
            }
        }
        let localIssues = issues.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        var perStore: [URL: LocalHistorySnapshot] = [:]
        for url in members.keys {
            try check()
            perStore[url] = LocalHistorySnapshot(
                records: records[url] ?? [],
                issues: (issues[url] ?? []).union(resolved.issues)
            )
        }
        try check()
        self.coverageIssues = resolved.issues.union(localIssues)
        self.history = LocalHistorySnapshot(
            records: resolved.records,
            issues: self.coverageIssues.union(failed.values)
        )
        self.stores = perStore
        self.failed = failed
    }
}
