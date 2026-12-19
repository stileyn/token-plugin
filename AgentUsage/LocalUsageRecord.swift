import Foundation

enum RecordingClient: String, Hashable, Sendable {
    case openCode = "opencode"
    case codex = "codex"
    case kimiCode = "kimi-code"
    case claudeCode = "claude-code"
}

struct LocalResponseIdentity: Hashable, Sendable {
    let client: RecordingClient
    let sessionID: String
    let responseID: String

    init(client: RecordingClient, sessionID: String, responseID: String) throws {
        guard !sessionID.isEmpty, !responseID.isEmpty else {
            throw LocalUsageError.missingIdentity
        }
        self.client = client
        self.sessionID = sessionID
        self.responseID = responseID
    }
}

enum LocalEventKind: Sendable {
    case assistant
    case compaction
    case toolResult
    case other

    var isModelResponse: Bool {
        self == .assistant || self == .compaction
    }
}

struct LocalUsageRecord: Equatable, Sendable {
    let identity: LocalResponseIdentity
    let timestamp: Date?
    let kind: LocalEventKind
    let providerID: String?
    let modelID: String?
    let tokens: LocalTokenUsage

    var countsAsRequest: Bool {
        self.kind.isModelResponse && self.tokens.total > 0
    }
}
