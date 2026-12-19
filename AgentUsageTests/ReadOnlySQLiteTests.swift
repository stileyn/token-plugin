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
}
