import Foundation
import Testing

struct OpenCodeUsageReaderTests {
    @Test
    func legacyCurrentAndMixedPreferOnlyOverlappingMessages() async throws {
        let reader = OpenCodeUsageReader()
        let limits = SQLiteUsageFixture.limits
        for (legacy, current) in [(true, false), (false, true), (true, true)] {
            let fixture = try SQLiteUsageFixture()
            try fixture.schema(
                legacy: legacy,
                current: current
            )
            if legacy {
                try fixture.message(
                    SQLiteMessageFixture(
                        id: "same",
                        session: "root",
                        sequence: 0,
                        kind: "assistant",
                        data: SQLiteUsageFixture.payload(
                            current: false
                        ),
                        current: false
                    )
                )
                try fixture.execute("INSERT INTO session VALUES('root', NULL, 9000000)")
            }
            if current {
                let payload = SQLiteUsageFixture.payload(
                    current: true,
                    input: "35",
                    extra: ""
                )
                try fixture.message(
                    SQLiteMessageFixture(
                        id: "same",
                        session: "root",
                        sequence: 0,
                        kind: "assistant",
                        data: payload,
                        current: true
                    )
                )
                try fixture.execute(
                    "INSERT INTO session_v2(id, tokens_input) VALUES('root', 9000000)"
                )
            }
            let before = try Data(contentsOf: fixture.url)
            let snapshot = try await reader.read(from: [fixture.url], limits: limits)
            #expect(snapshot.history.records.count == 1)
            #expect(snapshot.history.records.first?.tokens.total == (current ? 125 : 120))
            #expect(snapshot.history.issues.isEmpty)
            #expect(try Data(contentsOf: fixture.url) == before)
        }
    }

    @Test
    func migratedCompactionKeepsProvenLegacyUsageExactlyOnce() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(
            legacy: true,
            current: true
        )
        let summary = SQLiteUsageFixture.payload(
            current: false,
            input: "30",
            extra: ",\"summary\":true,\"parentID\":\"user\""
        )
        try fixture.message(
            SQLiteMessageFixture(
                id: "summary",
                session: "root",
                sequence: 0,
                kind: "assistant",
                data: summary,
                current: false
            )
        )
        try fixture.message(
            SQLiteMessageFixture(
                id: "user",
                session: "root",
                sequence: 1,
                kind: "compaction",
                data: "{\"status\":\"completed\"}",
                current: true
            )
        )
        let result = try await OpenCodeUsageReader().read(
            from: [fixture.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(result.history.records.count == 1)
        #expect(result.history.records.first?.tokens.total == 120)
        #expect(result.history.records.first?.identity.responseID == "summary")
        #expect(result.history.issues.isEmpty)
    }

    @Test
    func tokenlessV2CompactionCannotInventUsage() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(
            legacy: false,
            current: true
        )
        try fixture.message(
            SQLiteMessageFixture(
                id: "compact",
                session: "root",
                sequence: 1,
                kind: "compaction",
                data: "{\"status\":\"completed\"}",
                current: true
            )
        )
        let result = try await OpenCodeUsageReader().read(
            from: [fixture.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(result.history.records.isEmpty)
        #expect(result.history.issues == [OpenCodeCoverageIssue.missingCompactionUsage.rawValue])
    }

    @Test
    func malformedCountersAndJSONKeepValidContributionsWithCoverageGap() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(
            legacy: false,
            current: true
        )
        let numeric = ["30", "-1", "1.5", "9223372036854775808"].map { input in
            SQLiteUsageFixture.payload(
                current: true, input: input, extra: ",\"text\":\"SYNTHETIC_PRIVATE_TEXT\""
            )
        }
        let booleans = [
            ("input", "30"), ("output", "15"), ("reasoning", "5"),
            ("read", "60"), ("write", "10"),
        ].flatMap { field, validValue in
            ["true", "false"].map { boolean in
                SQLiteUsageFixture.payload(current: true).replacingOccurrences(
                    of: "\"\(field)\":\(validValue)", with: "\"\(field)\":\(boolean)"
                )
            }
        }
        for (index, payload) in (numeric + booleans).enumerated() {
            try fixture.message(
                SQLiteMessageFixture(
                    id: "row-\(index)",
                    session: "root",
                    sequence: index,
                    kind: "assistant",
                    data: payload,
                    current: true
                )
            )
        }
        try fixture.message(
            SQLiteMessageFixture(
                id: "malformed",
                session: "root",
                sequence: 6,
                kind: "assistant",
                data: "{",
                current: true
            )
        )
        let result = try await OpenCodeUsageReader().read(
            from: [fixture.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(result.history.records.count == 1)
        #expect(result.history.records.first?.tokens.total == 120)
        #expect(result.history.issues == [OpenCodeCoverageIssue.invalidRecord.rawValue])
        #expect(!String(reflecting: result).contains("SYNTHETIC_PRIVATE_TEXT"))
    }

    @Test
    func legacyParentMetadataDoesNotDiscardSubagentReplies() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(
            legacy: true,
            current: false
        )
        try fixture.execute(
            "INSERT INTO session VALUES('root', NULL, 99999), ('child', 'root', 99999)"
        )
        for session in ["root", "child"] {
            try fixture.message(
                SQLiteMessageFixture(
                    id: "reply-\(session)",
                    session: session,
                    sequence: 0,
                    kind: "assistant",
                    data: SQLiteUsageFixture.payload(
                        current: false
                    ),
                    current: false
                )
            )
        }
        let result = try await OpenCodeUsageReader().read(
            from: [fixture.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(result.history.records.count == 2)
        #expect(Set(result.history.records.map(\.identity.sessionID)) == ["root", "child"])
    }
    @Test
    func invalidV2OverlapDoesNotFallBackToAnOlderLegacyCount() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(legacy: true, current: true)
        try fixture.message(
            SQLiteMessageFixture(
                id: "same",
                session: "root",
                sequence: 0,
                kind: "assistant",
                data: SQLiteUsageFixture.payload(current: false),
                current: false
            )
        )
        try fixture.message(
            SQLiteMessageFixture(
                id: "same",
                session: "root",
                sequence: 0,
                kind: "assistant",
                data: "{",
                current: true
            )
        )
        let result = try await OpenCodeUsageReader().read(
            from: [fixture.url], limits: SQLiteUsageFixture.limits
        )
        #expect(result.history.records.isEmpty)
        #expect(result.history.issues == [OpenCodeCoverageIssue.invalidRecord.rawValue])
    }
}
