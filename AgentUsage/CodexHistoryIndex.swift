import Darwin
import Foundation

struct CodexIndexScope: Sendable {
    let store: String
    let identity: String

    init(root: URL, storeID: UUID) throws {
        var info = stat()
        guard lstat(root.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else {
            throw CodexReadError.invalidLocation
        }
        self.store = CodexFileInput.key(storeID.uuidString)
        self.identity = CodexFileInput.key("\(self.store):\(info.st_dev):\(info.st_ino)")
    }
}

struct CodexStagedIndex {
    let id: UUID
    let deltas: [CodexIndexDelta]
    let budget: CodexReadBudget
}

struct CodexIndexDelta: Sendable {
    let scope: CodexIndexScope
    let files: [String: CodexCachedFile]
}

final class CodexHistoryIndex {
    private let database: CodexIndexDatabase
    private let budget: CodexReadBudget

    init(url: URL, budget: CodexReadBudget) throws {
        self.database = try CodexIndexDatabase(url: url, budget: budget)
        self.budget = budget
    }

    func cached(scope: CodexIndexScope, name: String, compressed: Bool) -> CodexCachedFile? {
        do {
            guard let data = try self.database.payload(scope: scope.identity, name: name) else {
                return nil
            }
            let cached = try JSONDecoder().decode(CodexCachedFile.self, from: data)
            guard cached.isCompatible(self.budget.limits, compressed: compressed) else {
                return nil
            }
            for entry in cached.observations {
                try self.budget.check()
                _ = try entry.observation()
            }
            return cached
        } catch { return nil }
    }

    func commit(_ deltas: [CodexIndexDelta]) throws {
        try self.database.execute("BEGIN IMMEDIATE", values: [])
        do {
            for delta in deltas { try self.replace(delta) }
            try self.budget.check()
            try self.database.execute("COMMIT", values: [])
        } catch {
            try? self.database.execute("ROLLBACK", values: [])
            throw error
        }
    }

    func retain(_ stores: Set<UUID>) throws {
        let values = stores.map { Data(CodexFileInput.key($0.uuidString).utf8) }
        let placeholders = Array(repeating: "?", count: values.count).joined(separator: ",")
        try self.database.execute(
            "DELETE FROM files WHERE store NOT IN (\(placeholders))",
            values: values
        )
    }

    private func replace(_ delta: CodexIndexDelta) throws {
        try self.database.execute(
            "DELETE FROM files WHERE store = ? OR scope = ?",
            values: [Data(delta.scope.store.utf8), Data(delta.scope.identity.utf8)]
        )
        for (name, entry) in delta.files {
            try self.budget.check()
            let data = try JSONEncoder().encode(entry)
            guard data.count <= self.budget.limits.maximumExpandedBytes else {
                throw CodexReadError.limitExceeded
            }
            try self.database.execute(
                "INSERT INTO files(store, scope, name, payload) VALUES(?, ?, ?, ?)",
                values: [
                    Data(delta.scope.store.utf8), Data(delta.scope.identity.utf8),
                    Data(name.utf8), data,
                ]
            )
        }
    }
}
