import Foundation
import XCTest

final class OpenCodeMultiStoreTests: XCTestCase {
    func testSplitForkAndIdenticalParentCopiesReconcileBeforeUniquenessChecks() async throws {
        let direct = try SQLiteUsageFixture()
        let managed = try SQLiteUsageFixture()
        let copy = try SQLiteUsageFixture()
        for database in [direct, managed, copy] {
            try database.schema(legacy: false, current: true)
        }
        for database in [direct, copy] {
            try database.assistant(id: "a", session: "root", sequence: 1)
            try database.assistant(id: "b", session: "root", sequence: 2)
        }
        for database in [managed, copy] {
            try database.fork(session: "child", parent: "root", boundary: "b", type: "through")
        }
        try managed.assistant(id: "copy-a", session: "child", sequence: 1)
        try managed.assistant(id: "copy-b", session: "child", sequence: 2)
        try managed.assistant(id: "new", session: "child", sequence: 3)
        let reader = OpenCodeUsageReader()
        let roots = [direct.url, managed.url, copy.url]
        let result = try await reader.read(from: roots, limits: SQLiteUsageFixture.limits)
        XCTAssertEqual(result.history.records.count, 3)
        XCTAssertEqual(result.history.records.reduce(0) { $0 + $1.tokens.total }, 360)
        XCTAssertEqual(Set(result.history.records.map(\.identity.responseID)), ["a", "b", "new"])
        XCTAssertTrue(result.history.issues.isEmpty)
    }
    func testIndependentLegacyAndCurrentEqualIDsDoNotCollapseAcrossSessions() async throws {
        let direct = try SQLiteUsageFixture()
        let managed = try SQLiteUsageFixture()
        try direct.schema(legacy: false, current: true)
        try managed.schema(legacy: true, current: false)
        try direct.assistant(id: "same", session: "root", sequence: 1)
        let message = SQLiteMessageFixture(
            id: "same",
            session: "independent",
            sequence: 1,
            kind: "assistant",
            data: SQLiteUsageFixture.payload(current: false),
            current: false
        )
        try managed.message(message)
        let reader = OpenCodeUsageReader()
        let result = try await reader.read(
            from: [direct.url, managed.url], limits: SQLiteUsageFixture.limits
        )
        XCTAssertEqual(result.history.records.count, 2)
        XCTAssertEqual(result.history.records.reduce(0) { $0 + $1.tokens.total }, 240)
        XCTAssertTrue(result.history.issues.isEmpty)
    }

    func testMissingStoreKeepsCompletedPeerAndNamesItsGap() async throws {
        let direct = try SQLiteUsageFixture()
        try direct.schema(legacy: false, current: true)
        try direct.assistant(id: "a", session: "root", sequence: 1)
        let missing = direct.directory.appendingPathComponent("missing.sqlite")
        let reader = OpenCodeUsageReader()
        let result = try await reader.read(
            from: [direct.url, missing], limits: SQLiteUsageFixture.limits
        )
        XCTAssertEqual(result.history.records.count, 1)
        XCTAssertEqual(result.failed[missing], "OpenCode store 2 history unavailable")
        XCTAssertNil(result.stores[missing])
        XCTAssertTrue(try XCTUnwrap(result.stores[direct.url]).issues.isEmpty)
    }
    func testConflictingCopiesStayPartialEvenWhenALocalGapHasTheSameLabel() async throws {
        let direct = try SQLiteUsageFixture()
        let managed = try SQLiteUsageFixture()
        for database in [direct, managed] {
            try database.schema(legacy: false, current: true)
            try database.assistant(id: "a", session: "root", sequence: 1)
            try database.assistant(id: "b", session: "root", sequence: 2)
        }
        let malformed = SQLiteMessageFixture(
            id: "bad",
            session: "root",
            sequence: 3,
            kind: "assistant",
            data: SQLiteUsageFixture.payload(current: true, input: "true", extra: ""),
            current: true
        )
        try direct.message(malformed)
        let sql = "UPDATE session_message SET data=json_set(data,'$.tokens.input',31) WHERE id='a'"
        try managed.execute(sql)
        let reader = OpenCodeUsageReader()
        let result = try await reader.read(
            from: [direct.url, managed.url], limits: SQLiteUsageFixture.limits
        )
        XCTAssertEqual(result.history.records.map(\.identity.responseID), ["b"])
        let shared = OpenCodeCoverageIssue.invalidRecord.rawValue
        XCTAssertTrue(result.history.issues.contains(shared))
        XCTAssertTrue(try XCTUnwrap(result.stores[managed.url]).issues.contains(shared))
    }
}
