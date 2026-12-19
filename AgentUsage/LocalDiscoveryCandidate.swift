import Darwin
import Foundation

enum LocalDiscoveryIssue: String, Error, Hashable, Sendable {
    case unavailable = "Some local locations could not be checked."
    case outsideRoots = "A linked source needs manual selection."
    case remote = "Remote sources were excluded."
    case changed = "The source changed. Find it again."
    case limit = "Local source discovery reached its limit."
}

struct LocalDiscoveryIdentity: Hashable, Sendable {
    let source: LocalHistorySource
    let device: Int32
    let inode: UInt64
}

struct LocalDiscoverySnapshot: Sendable {
    let candidates: [LocalDiscoveryCandidate]
    let issues: Set<LocalDiscoveryIssue>
}

struct LocalDiscoveryMetadata {
    let volumeIsLocal: @Sendable (URL) throws -> Bool

    init() {
        self.volumeIsLocal = { url in
            try url.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal == true
        }
    }

    init(volumeIsLocal: @escaping @Sendable (URL) throws -> Bool) {
        self.volumeIsLocal = volumeIsLocal
    }

    static func isMissing(_ error: Error) -> Bool {
        let code = (error as? CocoaError)?.code
        return code == .fileNoSuchFile || code == .fileReadNoSuchFile
    }

    func candidate(
        _ location: LocalDiscoveryLocation,
        allowed: Set<String>,
        budget: CodexReadBudget
    ) throws -> LocalDiscoveryCandidate? {
        try budget.consumeFile()
        let canonical = location.url.resolvingSymlinksInPath().standardizedFileURL
        guard allowed.contains(canonical.path) else {
            throw LocalDiscoveryIssue.outsideRoots
        }
        try self.validate(canonical, source: location.source)
        let target: URL
        if location.source == .openCode {
            target = canonical
        } else {
            let home = try self.home(
                canonical,
                source: location.source,
                allowed: allowed,
                budget: budget
            )
            guard let home else {
                return nil
            }
            target = home
        }
        let identity = try self.identity(target, source: location.source)
        return LocalDiscoveryCandidate(
            id: identity,
            url: target,
            aliases: [location],
            allowedTargets: allowed
        )
    }

    func validate(_ url: URL, source: LocalHistorySource) throws {
        guard url.isFileURL, url.host == nil || url.host == "localhost" else {
            throw LocalDiscoveryIssue.outsideRoots
        }
        guard try self.volumeIsLocal(url) else { throw LocalDiscoveryIssue.remote }
        let values = try url.resourceValues(forKeys: [
            .isRegularFileKey, .isDirectoryKey, .isReadableKey,
        ])
        let typeMatches = source == .openCode ? values.isRegularFile : values.isDirectory
        guard typeMatches == true, values.isReadable == true else {
            throw LocalDiscoveryIssue.unavailable
        }
    }

    func identity(_ url: URL, source: LocalHistorySource) throws -> LocalDiscoveryIdentity {
        try self.validate(url, source: source)
        var attributes = stat()
        guard lstat(url.path, &attributes) == 0 else { throw LocalDiscoveryIssue.unavailable }
        let expected = source == .openCode ? S_IFREG : S_IFDIR
        guard attributes.st_mode & S_IFMT == expected else { throw LocalDiscoveryIssue.changed }
        return LocalDiscoveryIdentity(
            source: source,
            device: attributes.st_dev,
            inode: attributes.st_ino
        )
    }

    private func home(
        _ url: URL,
        source: LocalHistorySource,
        allowed: Set<String>,
        budget: CodexReadBudget
    ) throws -> URL? {
        let names = source == .codex ? ["sessions", "archived_sessions"] : ["sessions"]
        var target: URL?
        for name in names {
            try budget.consumeFile()
            let entry = url.appendingPathComponent(name)
            do {
                let resolved = entry.resolvingSymlinksInPath().standardizedFileURL
                let parent = resolved.deletingLastPathComponent()
                guard allowed.contains(parent.path) else {
                    throw LocalDiscoveryIssue.outsideRoots
                }
                try self.validate(resolved, source: source)
                guard target == nil || target == parent else {
                    throw LocalDiscoveryIssue.outsideRoots
                }
                target = parent
            } catch {
                if !Self.isMissing(error) { throw error }
            }
        }
        return target
    }
}

struct LocalDiscoveryCandidate: Identifiable, Sendable {
    let id: LocalDiscoveryIdentity
    let url: URL
    var aliases: [LocalDiscoveryLocation]
    let allowedTargets: Set<String>

    var source: LocalHistorySource { self.id.source }
}
