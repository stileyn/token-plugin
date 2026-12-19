#if DEBUG
    import Foundation

    struct LocalRecordFixture {
        var id: String
        var date: Date?
        var tokens: Int64 = 120
        var session = "session-a"
        var provider: String? = "commandcode"
        var model: String? = "model-a"
        var client: RecordingClient = .openCode
        var kind: LocalEventKind = .assistant

        func record() throws -> LocalUsageRecord {
            try LocalUsageRecord(
                identity: LocalResponseIdentity(
                    client: self.client,
                    sessionID: self.session,
                    responseID: self.id
                ),
                timestamp: self.date,
                kind: self.kind,
                providerID: self.provider,
                modelID: self.model,
                tokens: LocalTokenUsage(
                    uncachedInput: self.tokens,
                    cacheRead: 0,
                    cacheWrite: 0,
                    generatedOutput: 0
                )
            )
        }
    }
    enum LocalUsageFixtures {
        static func storeRead(
            _ records: [LocalUsageRecord],
            roots: [URL],
            issues: Set<String>
        ) throws -> LocalStoreReadResult {
            let identities = Set(records.map(\.identity))
            let members = Dictionary(uniqueKeysWithValues: roots.map { ($0, identities) })
            return try LocalStoreReadResult(
                resolved: LocalHistorySnapshot(records: records, issues: issues),
                members: members,
                issues: [:],
                failed: [:]
            ) { try Task.checkCancellation() }
        }

        static func date(_ value: String) throws -> Date {
            try Date(value, strategy: .iso8601)
        }

        static func calendar() throws -> Calendar {
            try self.calendar(timeZone: "UTC")
        }

        static func calendar(timeZone identifier: String) throws -> Calendar {
            guard let timeZone = TimeZone(identifier: identifier) else {
                throw LocalUsageError.invalidCounter
            }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            return calendar
        }
    }

#endif
