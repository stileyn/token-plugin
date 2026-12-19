import Foundation
import Testing

struct LocalHistoryReaderTests {
    @Test
    func selectedNativeBookmarkRestoresReadOnlyAndDisabledSourceCannotRead() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(legacy: false, current: true)
        try fixture.assistant(id: "reply", session: "root", sequence: 0)
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let selected = try await reader.prepare(fixture.url, kind: .openCode, stores: [])
        let before = try Data(contentsOf: fixture.url)
        let list = try LocalSourceList(stores: [selected], isLegacy: false)
        let result = try await reader.readSources([.openCode: list], cached: nil, gaps: [])
        #expect(result.selections[.openCode]?.stores.first?.isEnabled == true)
        #expect(result.history.records.count == 1)
        #expect(result.history.records.first?.tokens.total == 120)
        #expect(try Data(contentsOf: fixture.url) == before)
        let disabled = LocalHistoryStore(
            id: selected.id,
            bookmark: selected.bookmark,
            isEnabled: false
        )
        let disabledList = try LocalSourceList(stores: [disabled], isLegacy: false)
        let ignored = try await reader.readSources([.openCode: disabledList], cached: nil, gaps: [])
        #expect(ignored.history.records.isEmpty)
        #expect(ignored.failed.isEmpty)
    }

    @Test
    func malformedBookmarkCannotReachSQLite() async throws {
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            Issue.record("An invalid bookmark must not start a database read")
            return try LocalUsageFixtures.storeRead([], roots: urls, issues: [])
        }
        let source = LocalHistoryStore(id: UUID(), bookmark: Data([1, 2, 3]), isEnabled: true)
        let list = try LocalSourceList(stores: [source], isLegacy: false)
        let result = try await reader.readSources([.openCode: list], cached: nil, gaps: [])
        #expect(result.history.records.isEmpty)
        #expect(result.failed.count == 1)
    }
}
