import Testing

struct OpenCodeForkTests {
    @Test
    func sparseBeforeCutoffPreservesNewEqualValuedReply() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(
            legacy: false,
            current: true
        )
        try fixture.assistant(id: "parent-a", session: "root", sequence: 3)
        try fixture.user(id: "boundary", session: "root", sequence: 10)
        try fixture.fork(
            session: "child",
            parent: "root",
            boundary: "boundary",
            type: "before"
        )
        try fixture.assistant(id: "copy-a", session: "child", sequence: 3)
        try fixture.assistant(id: "new", session: "child", sequence: 4)
        let result = try await OpenCodeUsageReader().read(
            from: [fixture.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(result.history.issues.isEmpty)
        #expect(Set(result.history.records.map(\.identity.responseID)) == ["parent-a", "new"])
        #expect(result.history.records.reduce(0) { $0 + $1.tokens.total } == 240)
    }

    @Test
    func disputedParentSequenceStillBoundsSparseCopiedPrefix() async throws {
        let first = try SQLiteUsageFixture()
        let second = try SQLiteUsageFixture()
        for fixture in [first, second] {
            try fixture.schema(legacy: false, current: true)
            try fixture.assistant(id: "parent", session: "root", sequence: 3)
            try fixture.user(id: "boundary", session: "root", sequence: 10)
        }
        try second.execute(
            "UPDATE session_message SET data=json_set(data,'$.tokens.input',31) WHERE id='parent'"
        )
        for id in ["one", "two"] {
            try first.fork(session: id, parent: "root", boundary: "boundary", type: "before")
            try first.assistant(id: "copy-" + id, session: id, sequence: 3)
            try first.assistant(id: "new-" + id, session: id, sequence: 4)
        }
        let result = try await OpenCodeUsageReader().read(
            from: [first.url, second.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(Set(result.history.records.map(\.identity.responseID)) == ["new-one", "new-two"])
        #expect(result.history.records.reduce(0) { $0 + $1.tokens.total } == 240)
        #expect(!result.history.issues.isEmpty)
        try second.execute("UPDATE session_message SET seq=7 WHERE id='parent'")
        for id in ["one", "two"] {
            try first.assistant(id: "suffix-" + id, session: id, sequence: 8)
        }
        let divergent = try await OpenCodeUsageReader().read(
            from: [first.url, second.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(
            Set(divergent.history.records.map(\.identity.responseID)) == [
                "suffix-one", "suffix-two",
            ]
        )
        #expect(divergent.history.records.reduce(0) { $0 + $1.tokens.total } == 240)
        #expect(!divergent.history.issues.isEmpty)
    }

    @Test
    func beforeFirstParentRowCopiesNothing() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(
            legacy: false,
            current: true
        )
        try fixture.assistant(id: "parent-a", session: "root", sequence: 3)
        try fixture.fork(
            session: "child",
            parent: "root",
            boundary: "parent-a",
            type: "before"
        )
        try fixture.assistant(id: "new", session: "child", sequence: 1)
        let result = try await OpenCodeUsageReader().read(
            from: [fixture.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(result.history.records.count == 2)
        #expect(result.history.issues.isEmpty)
    }

    @Test
    func throughUserBoundaryAndNestedForksResolveOriginalSessions() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(
            legacy: false,
            current: true
        )
        try fixture.assistant(id: "parent-a", session: "root", sequence: 3)
        try fixture.message(
            SQLiteMessageFixture(
                id: "active",
                session: "root",
                sequence: 5,
                kind: "assistant",
                data: "{}",
                current: true
            )
        )
        try fixture.user(id: "boundary", session: "root", sequence: 10)
        try fixture.fork(
            session: "child",
            parent: "root",
            boundary: "boundary",
            type: "through"
        )
        try fixture.assistant(id: "copy-a", session: "child", sequence: 3)
        try fixture.user(id: "copy-user", session: "child", sequence: 10)
        try fixture.assistant(id: "child-new", session: "child", sequence: 11)
        try fixture.fork(
            session: "grandchild",
            parent: "child",
            boundary: "child-new",
            type: "through"
        )
        try fixture.assistant(id: "nested-a", session: "grandchild", sequence: 3)
        try fixture.assistant(id: "nested-child", session: "grandchild", sequence: 11)
        try fixture.assistant(id: "grandchild-new", session: "grandchild", sequence: 12)
        let result = try await OpenCodeUsageReader().read(
            from: [fixture.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(result.history.issues.isEmpty)
        #expect(
            Set(result.history.records.map(\.identity.responseID)) == [
                "parent-a", "child-new", "grandchild-new",
            ]
        )
        #expect(
            Set(result.history.records.map(\.identity.sessionID)) == [
                "root", "child", "grandchild",
            ]
        )
    }

    @Test
    func cyclicAncestryExcludesOnlyDisputedPrefixAndKeepsNewRows() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(
            legacy: false,
            current: true
        )
        for (session, parent) in [("a", "b"), ("b", "a")] {
            try fixture.assistant(id: session, session: session, sequence: 3)
            try fixture.assistant(id: "new-\(session)", session: session, sequence: 4)
            try fixture.fork(
                session: session,
                parent: parent,
                boundary: parent,
                type: "through"
            )
        }
        let result = try await OpenCodeUsageReader().read(
            from: [fixture.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(result.history.issues == [OpenCodeCoverageIssue.uncertainFork.rawValue])
        #expect(Set(result.history.records.map(\.identity.responseID)) == ["new-a", "new-b"])
    }

    @Test
    func mismatchedMetadataDoesNotInflateHistory() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(
            legacy: false,
            current: true
        )
        try fixture.assistant(id: "parent", session: "root", sequence: 0)
        try fixture.fork(
            session: "child",
            parent: "root",
            boundary: "parent",
            type: "through"
        )
        let altered = SQLiteUsageFixture.payload(
            current: true,
            input: "31",
            extra: ""
        )
        try fixture.message(
            SQLiteMessageFixture(
                id: "copy",
                session: "child",
                sequence: 0,
                kind: "assistant",
                data: altered,
                current: true
            )
        )
        try fixture.assistant(id: "new", session: "child", sequence: 1)
        let result = try await OpenCodeUsageReader().read(
            from: [fixture.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(result.history.issues == [OpenCodeCoverageIssue.uncertainFork.rawValue])
        #expect(result.history.records.count == 2)
    }
    @Test
    func maximumDepthBoundsOtherwiseValidInheritedHistory() async throws {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(legacy: false, current: true)
        try fixture.assistant(id: "original", session: "root", sequence: 0)
        try fixture.fork(session: "child", parent: "root", boundary: "original", type: "through")
        try fixture.assistant(id: "copy", session: "child", sequence: 0)
        try fixture.assistant(id: "new", session: "child", sequence: 1)
        let normal = try await OpenCodeUsageReader().read(
            from: [fixture.url],
            limits: SQLiteUsageFixture.limits
        )
        #expect(normal.history.issues.isEmpty)
        #expect(normal.history.records.count == 2)
        let shallow = OpenCodeReadLimits(
            timeout: .seconds(2),
            maximumRows: 1_000,
            maximumBytes: 100_000,
            progressInstructions: 100,
            maximumForkDepth: 1
        )
        let bounded = try await OpenCodeUsageReader().read(from: [fixture.url], limits: shallow)
        #expect(bounded.history.issues == [OpenCodeCoverageIssue.uncertainFork.rawValue])
        #expect(Set(bounded.history.records.map(\.identity.responseID)) == ["original", "new"])
    }
}
