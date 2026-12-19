import Foundation
import Testing

struct ReadOnlySQLiteTests {
    @Test
    func readonlyConnectionRejectsWritesAndNeverCreatesAMissingStore() throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.execute("CREATE TABLE original(value INTEGER); INSERT INTO original VALUES(7)")
        let before = try Data(contentsOf: fixture.url)
        let database = try ReadOnlySQLite(
            url: fixture.url,
            budget: SQLiteReadBudget(limits: SQLiteUsageFixture.limits)
        )
        #expect(throws: LocalStoreError.writeRejected) {
            try database.rows("DELETE FROM original")
        }
        #expect(try database.rows("SELECT value FROM original") == [["7"]])
        #expect(try database.rows("SELECT total_changes()") == [["0"]])
        #expect(try Data(contentsOf: fixture.url) == before)
        let missing = fixture.directory.appendingPathComponent("missing.sqlite")
        #expect(throws: LocalStoreError.openFailed) {
            try ReadOnlySQLite(
                url: missing,
                budget: SQLiteReadBudget(limits: SQLiteUsageFixture.limits)
            )
        }
        #expect(!FileManager.default.fileExists(atPath: missing.path))
    }

    @Test
    func activeQueryAndRowBudgetsAreBounded() throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.execute("CREATE TABLE original(value INTEGER)")
        let limits = OpenCodeReadLimits(
            timeout: .milliseconds(20),
            maximumRows: 10,
            maximumBytes: 100_000,
            progressInstructions: 1,
            maximumForkDepth: 8
        )
        let database = try ReadOnlySQLite(
            url: fixture.url,
            budget: SQLiteReadBudget(limits: limits)
        )
        #expect(throws: LocalStoreError.deadline) {
            try database.rows(
                "WITH RECURSIVE n(x) AS (VALUES(0) UNION ALL SELECT x+1 FROM n WHERE x<1000000000) SELECT sum(x) FROM n"
            )
        }
        let rowLimits = OpenCodeReadLimits(
            timeout: .seconds(2),
            maximumRows: 2,
            maximumBytes: 100_000,
            progressInstructions: 100,
            maximumForkDepth: 8
        )
        let rowDatabase = try ReadOnlySQLite(
            url: fixture.url,
            budget: SQLiteReadBudget(limits: rowLimits)
        )
        #expect(throws: LocalStoreError.budgetExceeded) {
            try rowDatabase.rows("SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3")
        }
    }

    @Test
    func busyAndCorruptStoresFailWithSanitizedErrors() throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(
            legacy: true,
            current: false
        )
        try fixture.execute("BEGIN EXCLUSIVE")
        let limits = OpenCodeReadLimits(
            timeout: .milliseconds(20),
            maximumRows: 100,
            maximumBytes: 100_000,
            progressInstructions: 100,
            maximumForkDepth: 8
        )
        do {
            let connection = try ReadOnlySQLite(
                url: fixture.url, budget: SQLiteReadBudget(limits: limits)
            )
            _ = try connection.rows("SELECT name FROM sqlite_schema")
            Issue.record("Expected a busy store")
        } catch {
            #expect(error as? LocalStoreError == .busy)
        }
        try fixture.execute("ROLLBACK")
        let corrupt = fixture.directory.appendingPathComponent("corrupt.sqlite")
        try Data("synthetic invalid database".utf8).write(to: corrupt)
        do {
            let connection = try ReadOnlySQLite(
                url: corrupt, budget: SQLiteReadBudget(limits: SQLiteUsageFixture.limits)
            )
            _ = try connection.rows("SELECT name FROM sqlite_schema")
            Issue.record("Expected a corrupt store")
        } catch {
            #expect(error as? LocalStoreError == .corrupt)
        }
    }

    @Test
    func liveWALContainsCommittedRowsWithoutACheckpoint() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.execute("PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0")
        try fixture.schema(
            legacy: false,
            current: true
        )
        try fixture.message(
            SQLiteMessageFixture(
                id: "first",
                session: "root",
                sequence: 0,
                kind: "assistant",
                data: SQLiteUsageFixture.payload(
                    current: true
                ),
                current: true
            )
        )
        let before = try Data(contentsOf: fixture.url)
        let first = try await OpenCodeUsageReader().read(
            from: [fixture.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(first.history.records.count == 1)
        #expect(try Data(contentsOf: fixture.url) == before)
        #expect(FileManager.default.fileExists(atPath: fixture.url.path + "-wal"))
        try fixture.message(
            SQLiteMessageFixture(
                id: "second",
                session: "root",
                sequence: 1,
                kind: "assistant",
                data: SQLiteUsageFixture.payload(
                    current: true
                ),
                current: true
            )
        )
        let next = try await OpenCodeUsageReader().read(
            from: [fixture.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(next.history.records.count == 2)
        #expect(next.history.records.reduce(0) { $0 + $1.tokens.total } == 240)
    }
    @Test
    func selectedConnectionsShareRowAndByteBudgets() throws {
        let first = try SQLiteUsageFixture()
        let second = try SQLiteUsageFixture()
        let base = SQLiteUsageFixture.limits
        let rowLimits = OpenCodeReadLimits(
            timeout: base.timeout,
            maximumRows: 2,
            maximumBytes: base.maximumBytes,
            progressInstructions: base.progressInstructions,
            maximumForkDepth: base.maximumForkDepth
        )
        let rows = try SQLiteReadBudget(limits: rowLimits)
        let rowFirst = try ReadOnlySQLite(url: first.url, budget: rows)
        let rowSecond = try ReadOnlySQLite(url: second.url, budget: rows)
        #expect(try rowFirst.rows("SELECT 1") == [["1"]])
        #expect(try rowSecond.rows("SELECT 2") == [["2"]])
        #expect(throws: LocalStoreError.budgetExceeded) { try rowSecond.rows("SELECT 3") }
        let byteLimits = OpenCodeReadLimits(
            timeout: base.timeout,
            maximumRows: base.maximumRows,
            maximumBytes: 5,
            progressInstructions: base.progressInstructions,
            maximumForkDepth: base.maximumForkDepth
        )
        let bytes = try SQLiteReadBudget(limits: byteLimits)
        let byteFirst = try ReadOnlySQLite(url: first.url, budget: bytes)
        let byteSecond = try ReadOnlySQLite(url: second.url, budget: bytes)
        #expect(try byteFirst.rows("SELECT 'aaaa'") == [["aaaa"]])
        #expect(throws: LocalStoreError.budgetExceeded) { try byteSecond.rows("SELECT 'bb'") }
    }

    @Test
    func aNewConnectionCannotRestartAnExpiredClientDeadline() async throws {
        let first = try SQLiteUsageFixture()
        let second = try SQLiteUsageFixture()
        let base = SQLiteUsageFixture.limits
        let limits = OpenCodeReadLimits(
            timeout: .seconds(1),
            maximumRows: base.maximumRows,
            maximumBytes: base.maximumBytes,
            progressInstructions: base.progressInstructions,
            maximumForkDepth: base.maximumForkDepth
        )
        let budget = try SQLiteReadBudget(limits: limits)
        let initial = try ReadOnlySQLite(url: first.url, budget: budget)
        #expect(try initial.rows("SELECT 1") == [["1"]])
        try await Task.sleep(for: limits.timeout)
        #expect(throws: LocalStoreError.deadline) {
            try ReadOnlySQLite(url: second.url, budget: budget)
        }
    }
}
