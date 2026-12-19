import Foundation

struct CodexHistoryFiles {
    let volumeIsLocal: @Sendable (URL) throws -> Bool

    static func key(_ url: URL, root: URL) throws -> String {
        let parent = root.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        guard path.hasPrefix(parent) else { throw CodexReadError.invalidLocation }
        return CodexFileInput.key(String(path.dropFirst(parent.count)))
    }

    func files(
        in root: URL,
        budget: CodexReadBudget,
        issues: inout Set<String>
    ) throws -> [URL] {
        guard root.isFileURL, root.host == nil || root.host == "localhost" else {
            throw CodexReadError.invalidLocation
        }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .volumeIsLocalKey]
        let values = try root.resourceValues(forKeys: keys)
        guard values.isDirectory == true, values.isSymbolicLink != true,
            try self.volumeIsLocal(root)
        else { throw CodexReadError.invalidLocation }
        var files: [URL] = []
        var foundDirectory = false
        for name in ["sessions", "archived_sessions"] {
            let directory = root.appendingPathComponent(name, isDirectory: true)
            guard FileManager.default.fileExists(atPath: directory.path) else { continue }
            let attributes = try directory.resourceValues(forKeys: keys)
            guard attributes.isDirectory == true, attributes.isSymbolicLink != true else {
                issues.insert("Codex invalid history directory")
                continue
            }
            foundDirectory = true
            guard try self.volumeIsLocal(directory) else {
                issues.insert("Codex remote history excluded")
                continue
            }
            let entries = try self.enumerate(directory, keys: keys, budget: budget, issues: &issues)
            files.append(contentsOf: entries)
        }
        guard foundDirectory else { throw CodexReadError.invalidLocation }
        return files
    }

    private func enumerate(
        _ directory: URL,
        keys: Set<URLResourceKey>,
        budget: CodexReadBudget,
        issues: inout Set<String>
    ) throws -> [URL] {
        var files: [URL] = []
        var enumerationFailed = false
        guard
            let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in
                    enumerationFailed = true
                    return false
                }
            )
        else { throw CodexReadError.invalidLocation }
        while let url = enumerator.nextObject() as? URL {
            try budget.consumeFile()
            guard try self.volumeIsLocal(url) else {
                enumerator.skipDescendants()
                issues.insert("Codex remote history excluded")
                continue
            }
            let entry = try url.resourceValues(forKeys: keys)
            if entry.isSymbolicLink == true {
                enumerator.skipDescendants()
                issues.insert("Codex symbolic link excluded")
                continue
            }
            guard entry.isDirectory != true else { continue }
            if url.lastPathComponent.hasSuffix(".jsonl") {
                files.append(url)
            } else if url.lastPathComponent.hasSuffix(".jsonl.zst") {
                files.append(url)
            }
        }
        guard !enumerationFailed else { throw CodexReadError.invalidLocation }
        return files
    }
}
