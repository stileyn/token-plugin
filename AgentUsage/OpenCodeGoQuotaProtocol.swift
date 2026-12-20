import Foundation

struct OpenCodeGoConnection: Equatable, Sendable {
    let credentialID: String
    let directory: String
}

private struct OpenCodeQuotaEnvelope<Value: Decodable>: Decodable {
    struct Location: Decodable { let directory: String }

    let location: Location
    let data: Value?
}

private struct OpenCodeQuotaCredential: Decodable {
    private enum CodingKeys: String, CodingKey {
        case kind = "type"
        case identifier = "id"
        case mechanism = "method"
        case health = "status"
        case extensionData = "experimental"
    }

    let type: String
    let id: String?
    let method: String?
    let hasAdditionalIdentity: Bool

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.type = try values.decode(String.self, forKey: .kind)
        self.id = try values.decodeIfPresent(String.self, forKey: .identifier)
        self.method = try values.decodeIfPresent(String.self, forKey: .mechanism)
        self.hasAdditionalIdentity = values.contains(.health) || values.contains(.extensionData)
    }
}

private struct OpenCodeQuotaIntegration: Decodable {
    let id: String
    let connections: [OpenCodeQuotaCredential]
}

private struct OpenCodeQuotaWorkspaceProof: Decodable {
    struct Workspace: Decodable { let id: String }

    let workspace: Workspace
}

private struct OpenCodeQuotaUsage: Decodable {
    struct Meter: Decodable {
        let percent: Double
        let limited: Bool
        let resetsAt: Double
    }

    struct Allowance: Decodable {
        let rolling: Meter
        let weekly: Meter
        let monthly: Meter
    }

    private enum CodingKeys: String, CodingKey {
        case allowance = "go"
    }

    let allowance: Allowance?

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.allowance =
            values.contains(.allowance)
            ? try values.decode(Allowance.self, forKey: .allowance) : nil
    }
}

private struct OpenCodeQuotaService: Decodable {
    let version: String
    let pid: Int32
}

enum OpenCodeGoQuotaProtocol {
    static let supportedVersion = "2.6.5"

    static func service(_ data: Data) throws -> Int32 {
        guard let service = try? JSONDecoder().decode(OpenCodeQuotaService.self, from: data),
            service.version == Self.supportedVersion, service.pid > 0
        else { throw QuotaFailure.authenticationRequired }
        return service.pid
    }

    static func connection(_ data: Data, directory: URL) throws -> OpenCodeGoConnection {
        let response = try? JSONDecoder().decode(
            OpenCodeQuotaEnvelope<OpenCodeQuotaIntegration>.self,
            from: data
        )
        guard let response, response.location.directory == directory.path,
            let integration = response.data, integration.id == "opencode",
            let active = integration.connections.first,
            active.type == "credential", active.method == "oauth",
            !active.hasAdditionalIdentity,
            let id = active.id, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw QuotaFailure.authenticationRequired }
        let ids = integration.connections.compactMap(\.id)
        guard Set(ids).count == ids.count else { throw QuotaFailure.authenticationRequired }
        return OpenCodeGoConnection(credentialID: id, directory: directory.path)
    }

    static func reading(
        _ data: Data,
        identity: QuotaIdentity,
        observedAt: Date,
        maximumWindows: Int
    ) throws -> QuotaReading {
        let response = try? JSONDecoder().decode(
            OpenCodeQuotaEnvelope<OpenCodeQuotaUsage>.self,
            from: data
        )
        guard let usage = response?.data else { throw QuotaFailure.invalidResponse }
        let windows = try usage.allowance.map(Self.windows) ?? []
        let reading = QuotaReading(
            identity: identity,
            plan: usage.allowance == nil ? nil : "Go",
            windows: windows,
            observedAt: observedAt,
            isComplete: true
        )
        try reading.validate(maximumWindows: maximumWindows, now: observedAt)
        return reading
    }

    static func identity(
        _ data: Data,
        connection: OpenCodeGoConnection,
        expected: QuotaIdentity?
    ) throws -> QuotaIdentity {
        let proof = try? JSONDecoder().decode(
            OpenCodeQuotaEnvelope<OpenCodeQuotaWorkspaceProof>.self,
            from: data
        )
        guard let proof, proof.location.directory == connection.directory,
            let workspace = proof.data?.workspace
        else { throw QuotaFailure.authenticationRequired }
        let identity = try QuotaIdentity(
            providerID: "opencode-go",
            accountID: connection.credentialID,
            workspaceID: workspace.id
        )
        guard expected.map({ $0 == identity }) ?? true else {
            throw QuotaFailure.authenticationRequired
        }
        return identity
    }

    private static func windows(
        _ allowance: OpenCodeQuotaUsage.Allowance
    ) throws -> [QuotaReadingWindow] {
        try [
            ("rolling", "Rolling", allowance.rolling), ("weekly", "Weekly", allowance.weekly),
            ("monthly", "Monthly", allowance.monthly),
        ]
        .map { id, name, meter in
            guard meter.percent.isFinite, (0...100).contains(meter.percent) else {
                throw QuotaFailure.invalidResponse
            }
            return try QuotaReadingWindow(
                id: id,
                name: name,
                usedPercent: QuotaValues.percent(meter.percent, unit: .percent),
                isBlocked: meter.limited,
                resetAt: QuotaValues.instant(meter.resetsAt, unit: .milliseconds),
                resetRule: name + " window"
            )
        }
    }
}
