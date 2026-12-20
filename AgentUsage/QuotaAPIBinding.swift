import Foundation

enum QuotaAPIKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case kimiChina = "kimi-china"
    case kimiInternational = "kimi-international"
    case commandCode = "command-code"

    var id: String { self.rawValue }
    var name: String { self == .commandCode ? "Command Code" : "Kimi Code" }
    var region: KimiQuotaRegion? {
        switch self {
        case .kimiChina:
            .china

        case .kimiInternational:
            .international

        case .commandCode:
            nil
        }
    }
    var displayName: String { self.region.map { self.name + " · " + $0.name } ?? self.name }
    var version: String {
        switch self {
        case .kimiChina, .kimiInternational:
            KimiQuotaProtocol.supportedVersion

        case .commandCode:
            CommandCodeQuotaProtocol.supportedVersion
        }
    }
    var disclosure: String {
        if self == .commandCode {
            return """
                Sends the entered Command Code key only to api.commandcode.ai to verify its user and
                organization and read subscription and included limits. GOAT through OpenCode is a
                Command Code connection, separate from OpenCode Go. No models or usage reports are requested.
                Monthly usage remains unavailable without verified provider evidence.
                """
        }
        return """
            Sends the entered Kimi Code key only to the selected region's official service to verify
            its user and current workspace and read supplied limits. API-key compatibility is unverified.
            No OAuth, browser, client credentials or other region is tried. No model or report is requested.
            Monthly is the shared membership pool, with Code share shown separately.
            """
    }
    var fallback: String {
        self == .commandCode
            ? "Check Command Code Studio. Command Code Go has no supported Provider API limits here."
            : "Check the selected Kimi Code Console or /usage. A Kimi Open Platform key is a different product."
    }
}

struct QuotaAPIKey: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private static let maximumBytes = 4_096
    private static let printableBytes: ClosedRange<UInt8> = 33...126
    let id: UUID
    let value: String

    var description: String { "API key (redacted)" }
    var debugDescription: String { self.description }

    init(id: UUID, value: String) throws {
        guard !value.isEmpty, value.utf8.count <= Self.maximumBytes,
            value.utf8.allSatisfy({ Self.printableBytes.contains($0) })
        else { throw QuotaFailure.authenticationRequired }
        self.id = id
        self.value = value
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

struct QuotaAPIBinding: Equatable, Sendable {
    let kind: QuotaAPIKind
    let key: QuotaAPIKey
}
