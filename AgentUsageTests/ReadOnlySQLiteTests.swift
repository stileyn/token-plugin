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
            limits: SQLiteUsageFixture.limits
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
                limits: SQLiteUsageFixture.limits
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
            limits: limits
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
            limits: rowLimits
        )
        #expect(throws: LocalStoreError.budgetExceeded) {
            try rowDatabase.rows("SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3")
        }
    }

    @Test
    func busyAndCorruptStoresFailWithSanitizedErrors() async throws {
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
            _ = try await OpenCodeUsageReader().read(
                from: fixture.url,
                limits: limits
            )
            Issue.record("Expected a busy store")
        } catch {
            #expect(error as? LocalStoreError == .busy)
        }
        try fixture.execute("ROLLBACK")
        let corrupt = fixture.directory.appendingPathComponent("corrupt.sqlite")
        try Data("synthetic invalid database".utf8).write(to: corrupt)
        do {
            _ = try await OpenCodeUsageReader().read(
                from: corrupt,
                limits: SQLiteUsageFixture.limits
            )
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
            from: fixture.url,
            limits: SQLiteUsageFixture.limits
        )
        #expect(first.records.count == 1)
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
            from: fixture.url,
            limits: SQLiteUsageFixture.limits
        )
        #expect(next.records.count == 2)
        #expect(next.records.reduce(0) { $0 + $1.tokens.total } == 240)
    }
}
