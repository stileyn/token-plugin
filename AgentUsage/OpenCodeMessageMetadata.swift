import Foundation

struct OpenCodeForkMetadata: Decodable, Equatable {
    let sessionID: String
    let parentSessionID: String
    let boundaryID: String
    let boundaryType: String
}

enum OpenCodeCoverageIssue: String, Hashable, Sendable {
    case invalidRecord = "OpenCode invalid usage metadata"
    case uncertainFork = "OpenCode uncertain inherited history"
    case missingCompactionUsage = "OpenCode compaction usage unavailable"
    case conflictingMigration = "OpenCode conflicting migration usage"
}

struct OpenCodeReadSnapshot: Sendable {
    let records: [LocalUsageRecord]
    let issues: Set<OpenCodeCoverageIssue>
}

struct OpenCodeMessageMetadata: Decodable, Equatable {
    private static let millisecondsPerSecond = 1_000.0

    let id: String
    let sessionID: String
    let sequence: Int64?
    let kind: String?
    let created: Int64?
    let providerID: String?
    let modelID: String?
    let counters: RecordedTokenCounters?
    let summary: Bool
    let parentID: String?

    var identity: LocalResponseIdentity {
        get throws {
            try LocalResponseIdentity(
                client: .openCode,
                sessionID: self.sessionID,
                responseID: self.id
            )
        }
    }

    func record() throws -> LocalUsageRecord? {
        guard self.kind == "assistant" || self.kind == "compaction", let counters else {
            return nil
        }
        let tokens = try counters.normalized(using: .separateComponents)
        guard tokens.total > 0 else {
            return nil
        }
        let timestamp = self.created.flatMap { value in
            value >= 0
                ? Date(timeIntervalSince1970: Double(value) / Self.millisecondsPerSecond) : nil
        }
        return try LocalUsageRecord(
            identity: self.identity,
            timestamp: timestamp,
            kind: self.kind == "compaction" || self.summary == true ? .compaction : .assistant,
            providerID: self.providerID,
            modelID: self.modelID,
            tokens: tokens
        )
    }

    func matchesInherited(_ other: Self) -> Bool {
        self.kind == other.kind && self.created == other.created
            && self.providerID == other.providerID && self.modelID == other.modelID
            && self.counters == other.counters
    }
}
