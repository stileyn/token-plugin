import Foundation

enum CodexObservationKind: String, Codable, Sendable {
    case exact = "response"
    case legacy = "cumulative"
    case guardian = "forwarded"
}

struct CodexUsageResumeState: Codable, Equatable, Sendable {
    let session: CodexSessionMetadata?
    let model: String?
    let previous: CodexTokenCounters?
}

struct CodexUsageObservation: Sendable {
    let counters: CodexTokenCounters
    let isArchive: Bool
    let isOriginal: Bool
    let record: LocalUsageRecord
    let kind: CodexObservationKind
    let cumulative: CodexTokenCounters?
    let parentThreadID: String?
    let rootTurnID: String?
}

final class CodexFileUsage {
    private static let legacyPrefix = "legacy:"
    private let isArchive: Bool
    private let decoder = JSONDecoder()
    private let fractionalDate = ISO8601DateFormatter()
    private let plainDate = ISO8601DateFormatter()
    private var session: CodexSessionMetadata?
    private var model: String?
    private var previous: CodexTokenCounters?
    private(set) var observations: [CodexUsageObservation] = []
    private(set) var issues: Set<String> = []

    var resumeState: CodexUsageResumeState {
        CodexUsageResumeState(session: self.session, model: self.model, previous: self.previous)
    }

    init(isArchive: Bool) {
        self.isArchive = isArchive
        self.fractionalDate.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func restore(_ state: CodexUsageResumeState) {
        self.session = state.session
        self.model = state.model
        self.previous = state.previous
    }

    func consume(_ data: Data) {
        do {
            let line = try self.decoder.decode(CodexRolloutMetadata.self, from: data)
            let date = line.timestamp.flatMap { timestamp in
                self.fractionalDate.date(from: timestamp) ?? self.plainDate.date(from: timestamp)
            }
            switch line.item {
            case .session(let metadata):
                guard self.session == nil || self.session?.threadID == metadata.threadID else {
                    self.session = nil
                    self.previous = nil
                    self.model = nil
                    throw LocalUsageError.missingIdentity
                }
                self.session = metadata

            case .model(let model):
                self.model = model

            case .response(let response):
                try self.appendResponse(response, date: date)

            case .legacy(let legacy):
                try self.appendLegacy(legacy, date: date)

            case .guardian(let forwarded):
                try self.appendGuardian(forwarded, date: date)

            case .ignored:
                break
            }
        } catch {
            self.issues.insert("Codex invalid record")
        }
    }

    private func appendResponse(_ response: CodexResponseMetadata, date: Date?) throws {
        guard !response.responseID.isEmpty, date != nil else {
            throw LocalUsageError.missingIdentity
        }
        let identity = try LocalResponseIdentity(
            client: .codex,
            sessionID: response.threadID,
            responseID: "response:" + response.responseID
        )
        let sameThread = response.threadID == self.session?.threadID
        let record = LocalUsageRecord(
            identity: identity,
            timestamp: date,
            kind: .assistant,
            providerID: sameThread ? self.session?.provider : nil,
            modelID: response.modelID ?? (sameThread ? self.model : nil),
            tokens: try response.counters.normalized()
        )
        self.observations.append(
            CodexUsageObservation(
                counters: response.counters,
                isArchive: self.isArchive,
                isOriginal: sameThread,
                record: record,
                kind: .exact,
                cumulative: response.cumulative,
                parentThreadID: sameThread ? self.session?.parentThreadID : nil,
                rootTurnID: response.rootTurnID
            )
        )
    }

    private func appendLegacy(_ legacy: CodexLegacyMetadata, date: Date?) throws {
        let last = try legacy.last.normalized()
        guard last.total > 0 else {
            return
        }
        defer { self.previous = legacy.cumulative }
        guard date != nil else { throw LocalUsageError.missingIdentity }
        if legacy.cumulative == self.previous {
            return
        }
        guard let session = self.session, session.forkedFrom == nil,
            legacy.cumulative.progresses(from: self.previous, by: legacy.last)
        else {
            self.issues.insert("Codex ambiguous legacy progression")
            return
        }
        let identity = try LocalResponseIdentity(
            client: .codex,
            sessionID: session.threadID,
            responseID: Self.legacyPrefix + legacy.cumulative.fingerprint
        )
        self.observations.append(
            CodexUsageObservation(
                counters: legacy.last,
                isArchive: self.isArchive,
                isOriginal: true,
                record: LocalUsageRecord(
                    identity: identity,
                    timestamp: date,
                    kind: .assistant,
                    providerID: session.provider,
                    modelID: self.model,
                    tokens: last
                ),
                kind: .legacy,
                cumulative: legacy.cumulative,
                parentThreadID: nil,
                rootTurnID: nil
            )
        )
    }

    private func appendGuardian(_ forwarded: CodexGuardianMetadata, date: Date?) throws {
        guard let guardian = forwarded.attribution, let usage = forwarded.counters else {
            return
        }
        guard let session = self.session, !forwarded.responseID.isEmpty, date != nil else {
            throw LocalUsageError.missingIdentity
        }
        let identity = try LocalResponseIdentity(
            client: .codex,
            sessionID: session.threadID,
            responseID: "response:" + forwarded.responseID
        )
        self.observations.append(
            CodexUsageObservation(
                counters: usage,
                isArchive: self.isArchive,
                isOriginal: true,
                record: LocalUsageRecord(
                    identity: identity,
                    timestamp: date,
                    kind: .assistant,
                    providerID: session.provider,
                    modelID: guardian.modelID,
                    tokens: try usage.normalized()
                ),
                kind: .guardian,
                cumulative: nil,
                parentThreadID: session.threadID,
                rootTurnID: guardian.parentTurnID
            )
        )
    }
}
