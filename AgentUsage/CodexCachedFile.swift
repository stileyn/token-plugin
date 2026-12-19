import Foundation

struct CodexCachedObservation: Codable, Equatable, Sendable {
    let counters: CodexTokenCounters
    let isArchive: Bool
    let isOriginal: Bool
    let sessionID: String
    let responseID: String
    let timestamp: Date?
    let providerID: String?
    let modelID: String?
    let kind: CodexObservationKind
    let cumulative: CodexTokenCounters?
    let parentThreadID: String?
    let rootTurnID: String?

    init(_ observation: CodexUsageObservation) {
        self.counters = observation.counters
        self.isArchive = observation.isArchive
        self.isOriginal = observation.isOriginal
        self.sessionID = observation.record.identity.sessionID
        self.responseID = observation.record.identity.responseID
        self.timestamp = observation.record.timestamp
        self.providerID = observation.record.providerID
        self.modelID = observation.record.modelID
        self.kind = observation.kind
        self.cumulative = observation.cumulative
        self.parentThreadID = observation.parentThreadID
        self.rootTurnID = observation.rootTurnID
    }

    func observation() throws -> CodexUsageObservation {
        guard self.timestamp != nil else { throw LocalUsageError.missingIdentity }
        return try CodexUsageObservation(
            counters: self.counters,
            isArchive: self.isArchive,
            isOriginal: self.isOriginal,
            record: LocalUsageRecord(
                identity: LocalResponseIdentity(
                    client: .codex,
                    sessionID: self.sessionID,
                    responseID: self.responseID
                ),
                timestamp: self.timestamp,
                kind: .assistant,
                providerID: self.providerID,
                modelID: self.modelID,
                tokens: self.counters.normalized()
            ),
            kind: self.kind,
            cumulative: self.cumulative,
            parentThreadID: self.parentThreadID,
            rootTurnID: self.rootTurnID
        )
    }
}

struct CodexCachedFile: Codable, Equatable, Sendable {
    static let parserVersion = 1
    let version: Int
    let maximumRecordBytes: Int
    let maximumWindowLog: Int32
    let stamp: CodexFileStamp
    let offset: Int
    let digest: String
    let expandedBytes: Int
    let records: Int
    let state: CodexUsageResumeState
    let observations: [CodexCachedObservation]
    let issues: Set<String>

    func isCompatible(_ limits: CodexReadLimits, compressed: Bool) -> Bool {
        self.version == Self.parserVersion
            && self.maximumRecordBytes == limits.maximumRecordBytes
            && self.maximumWindowLog == limits.maximumWindowLog
            && self.offset >= 0 && Int64(self.offset) <= self.stamp.size
            && (compressed
                ? Int64(self.offset) == self.stamp.size : self.expandedBytes == self.offset)
            && self.expandedBytes >= 0 && self.records >= 0
            && self.records <= limits.maximumRecords
            && self.observations.count <= self.records
            && self.observations.allSatisfy { $0.isArchive == compressed }
    }
}
