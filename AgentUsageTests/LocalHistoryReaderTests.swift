import Foundation
import Testing

struct LocalHistoryReaderTests {
    @Test
    func selectedNativeBookmarkRestoresReadOnlyAndDisabledSourceCannotRead() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(legacy: false, current: true)
        try fixture.assistant(id: "reply", session: "root", sequence: 0)
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let selected = try await reader.selection(for: fixture.url, source: .openCode)
        let before = try Data(contentsOf: fixture.url)
        let result = try await reader.read(selected, kind: .openCode)
        #expect(result.source.isEnabled)
        #expect(result.history.records.count == 1)
        #expect(result.history.records.first?.tokens.total == 120)
        #expect(try Data(contentsOf: fixture.url) == before)
        let disabled = LocalSourceSelection(bookmark: selected.bookmark, isEnabled: false)
        await #expect(throws: LocalStoreError.invalidLocation) {
            try await reader.read(disabled, kind: .openCode)
        }
    }

    @Test
    func malformedBookmarkCannotReachSQLite() async {
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { _, _ in
            Issue.record("An invalid bookmark must not start a database read")
            return OpenCodeReadSnapshot(records: [], issues: [])
        }
        let source = LocalSourceSelection(bookmark: Data([1, 2, 3]), isEnabled: true)
        await #expect(throws: (any Error).self) {
            try await reader.read(source, kind: .openCode)
        }
    }
}
