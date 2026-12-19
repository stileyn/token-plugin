import Foundation

actor LocalSourceDiscovery {
    private let metadata: LocalDiscoveryMetadata

    init() {
        self.metadata = LocalDiscoveryMetadata { url in
            try url.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal == true
        }
    }

    init(volumeIsLocal: @escaping @Sendable (URL) throws -> Bool) {
        self.metadata = LocalDiscoveryMetadata(volumeIsLocal: volumeIsLocal)
    }

    func find(
        in locations: LocalDiscoveryLocations,
        approved: [LocalDiscoveryLocation],
        limits: CodexReadLimits
    ) throws -> LocalDiscoverySnapshot {
        let budget = try CodexReadBudget(limits: limits)
        let normalized = LocalDiscoveryLocations(
            home: locations.home.resolvingSymlinksInPath(),
            applicationSupport: locations.applicationSupport.resolvingSymlinksInPath()
        )
        var issues: Set<LocalDiscoveryIssue> = []
        var entries = normalized.fixed
        for collection in normalized.collections {
            do {
                let profiles = try self.profiles(collection, budget: budget, issues: &issues)
                entries.append(contentsOf: profiles)
            } catch {
                try self.handle(error, issues: &issues)
            }
        }
        let groups = Dictionary(grouping: entries + approved, by: \.source)
        let allowedTargets = groups.mapValues { Set($0.map(\.url.standardizedFileURL.path)) }
        var candidates: [LocalDiscoveryCandidate] = []
        var indices: [LocalDiscoveryIdentity: Int] = [:]
        for entry in entries {
            try budget.check()
            let allowed = allowedTargets[entry.source] ?? []
            do {
                guard
                    let found = try self.metadata.candidate(entry, allowed: allowed, budget: budget)
                else { continue }
                if let index = indices[found.id] {
                    candidates[index].aliases.append(entry)
                } else {
                    indices[found.id] = candidates.count
                    candidates.append(found)
                }
            } catch {
                try self.handle(error, issues: &issues)
            }
        }
        return LocalDiscoverySnapshot(candidates: candidates, issues: issues)
    }

    func revalidate(_ candidate: LocalDiscoveryCandidate, limits: CodexReadLimits) throws -> URL {
        let budget = try CodexReadBudget(limits: limits)
        let location = LocalDiscoveryLocation(
            source: candidate.source, label: "", url: candidate.url
        )
        guard
            let current = try self.metadata.candidate(
                location, allowed: candidate.allowedTargets, budget: budget
            ), current.id == candidate.id, current.url == candidate.url
        else {
            throw LocalDiscoveryIssue.changed
        }
        return current.url
    }

    private func profiles(
        _ collection: LocalDiscoveryCollection,
        budget: CodexReadBudget,
        issues: inout Set<LocalDiscoveryIssue>
    ) throws -> [LocalDiscoveryLocation] {
        try budget.consumeFile()
        let expected = collection.root.standardizedFileURL
        guard expected.resolvingSymlinksInPath().standardizedFileURL.path == expected.path else {
            throw LocalDiscoveryIssue.outsideRoots
        }
        try self.metadata.validate(expected, source: .codex)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        guard try collection.root.resourceValues(forKeys: keys).isSymbolicLink != true else {
            throw LocalDiscoveryIssue.outsideRoots
        }
        var failed = false
        guard
            let iterator = FileManager.default.enumerator(
                at: collection.root,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in
                    failed = true
                    return true
                }
            )
        else { throw LocalDiscoveryIssue.unavailable }
        var entries: [LocalDiscoveryLocation] = []
        while let url = iterator.nextObject() as? URL {
            iterator.skipDescendants()
            try budget.consumeFile()
            do {
                let values = try url.resourceValues(forKeys: keys)
                guard values.isSymbolicLink != true else { throw LocalDiscoveryIssue.outsideRoots }
                guard values.isDirectory == true else { continue }
                entries.append(collection.location(for: url))
            } catch {
                try self.handle(error, issues: &issues)
            }
        }
        if failed { issues.insert(.unavailable) }
        return entries.sorted { $0.url.path < $1.url.path }
    }

    private func handle(_ error: Error, issues: inout Set<LocalDiscoveryIssue>) throws {
        if error is CancellationError { throw CancellationError() }
        if error as? CodexReadError == .limitExceeded { throw error }
        if !LocalDiscoveryMetadata.isMissing(error) {
            issues.insert(error as? LocalDiscoveryIssue ?? .unavailable)
        }
    }
}
