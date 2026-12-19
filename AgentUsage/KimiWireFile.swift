import Foundation

struct KimiUsageEvent: Equatable, Sendable {
    let ordinal: Int
    let time: Double
    let model: String
    let scope: String?
    let tokens: LocalTokenUsage

    func matches(_ other: Self) -> Bool {
        self.time == other.time && self.model == other.model
            && self.scope == other.scope && self.tokens == other.tokens
    }
}

private struct KimiWireMetadata: Decodable {
    enum CodingKeys: String, CodingKey {
        case version = "protocol_version"
        case minimumVersion = "min_protocol_version"
        case createdAt = "created_at"
    }

    let version: String
    let minimumVersion: String?
    let createdAt: Double
}

final class KimiWireFile {
    private struct Header: Decodable {
        let type: String
    }

    private struct Marker: Decodable {
        let agentId: String
        let time: Double
    }

    private struct Usage: Decodable {
        let inputOther: Int64
        let output: Int64
        let inputCacheRead: Int64?
        let inputCacheCreation: Int64
        let source: String?
    }

    private struct Record: Decodable {
        let agentId: String
        let model: String
        let usage: Usage
        let usageScope: String?
        let time: Double
    }

    private static let versions: Set<String> = ["1.0", "1.1", "1.2", "1.3", "1.4", "1.5"]
    let agent: String
    private(set) var events: [KimiUsageEvent] = []
    private(set) var issues: Set<String> = []
    private(set) var inheritedCount: Int?
    private(set) var createdAt: Double?
    private(set) var hasInvalidMarker = false
    private var ordinal = 0
    private var supported = false
    private var hasMetadata = false

    init(agent: String) {
        self.agent = agent
    }

    func consume(_ data: Data) {
        do {
            let type = try JSONDecoder().decode(Header.self, from: data).type
            if !self.hasMetadata {
                self.hasMetadata = true
                guard type == "metadata" else {
                    self.issues.insert("Kimi unsupported wire format")
                    return
                }
                let metadata = try JSONDecoder().decode(KimiWireMetadata.self, from: data)
                guard metadata.createdAt.isFinite, metadata.createdAt > 0 else {
                    self.issues.insert("Kimi unsupported wire format")
                    return
                }
                self.createdAt = metadata.createdAt
                self.supported =
                    Self.versions.contains(metadata.version)
                    && metadata.minimumVersion.map(Self.versions.contains) != false
                if !self.supported { self.issues.insert("Kimi unsupported wire format") }
                return
            }
            guard self.supported else {
                return
            }
            if type == "metadata" {
                self.supported = false
                self.issues.insert("Kimi unsupported wire format")
            } else if type == "forked" {
                self.marker(data)
            } else if type == "usage.record" {
                self.ordinal += 1
                try self.record(data)
            }
        } catch {
            if !self.supported { self.issues.insert("Kimi unsupported wire format") }
            self.issues.insert("Kimi invalid or incomplete record")
        }
    }

    func finish() {
        if !self.hasMetadata { self.issues.insert("Kimi unsupported wire format") }
    }

    private func marker(_ data: Data) {
        guard let marker = try? JSONDecoder().decode(Marker.self, from: data),
            marker.agentId == self.agent, marker.time.isFinite, marker.time > 0
        else {
            self.inheritedCount = nil
            self.hasInvalidMarker = true
            self.issues.insert("Kimi invalid fork provenance")
            return
        }
        self.inheritedCount = self.ordinal
        self.hasInvalidMarker = false
    }

    private func record(_ data: Data) throws {
        let record = try JSONDecoder().decode(Record.self, from: data)
        guard record.agentId == self.agent, !record.model.isEmpty, record.time.isFinite,
            record.time > 0,
            record.usageScope.map({ ["turn", "session", "prediction"].contains($0) }) != false
        else {
            self.issues.insert("Kimi invalid record identity")
            return
        }
        guard record.usage.source == nil || record.usage.source == "remote" else {
            self.issues.insert("Kimi estimated or partial usage excluded")
            return
        }
        let usage = record.usage
        let tokens = try LocalTokenUsage(
            uncachedInput: usage.inputOther,
            cacheRead: usage.inputCacheRead ?? 0,
            cacheWrite: usage.inputCacheCreation,
            generatedOutput: usage.output
        )
        if tokens.total == 0, usage.inputCacheRead == nil {
            self.issues.insert("Kimi usage not reported")
            return
        }
        let event = KimiUsageEvent(
            ordinal: self.ordinal,
            time: record.time,
            model: record.model,
            scope: record.usageScope,
            tokens: tokens
        )
        self.events.append(event)
    }
}
