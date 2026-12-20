import Foundation

enum QuotaSubscriptionID: Equatable, Hashable, Sendable {
    case client(QuotaClientKind)
    case api(kind: QuotaAPIKind, id: UUID)
    case ephemeral(UUID)

    var token: String {
        switch self {
        case .client(.codex):
            "client:codex"

        case .client(.openCode):
            "client:opencode-go"

        case .api(kind: .kimiChina, let id):
            "api:\(QuotaAPIKind.kimiChina.rawValue):\(id.uuidString)"

        case .api(kind: .kimiInternational, let id):
            "api:\(QuotaAPIKind.kimiInternational.rawValue):\(id.uuidString)"

        case .api(kind: .commandCode, let id):
            "api:\(QuotaAPIKind.commandCode.rawValue):\(id.uuidString)"

        case .ephemeral(let id):
            "ephemeral:\(id.uuidString)"
        }
    }

    var isPersistent: Bool {
        if case .ephemeral = self {
            return false
        }
        return true
    }

    var label: String {
        switch self {
        case .client(let kind):
            kind == .codex ? "Codex" : "OpenCode Go"

        case .api(let kind, _):
            kind.displayName

        case .ephemeral:
            "Subscription"
        }
    }

    var defaultRank: Int {
        switch self {
        case .client(.codex):
            SubscriptionLayoutConstants.codexRank

        case .client(.openCode):
            SubscriptionLayoutConstants.openCodeRank

        case .api(kind: .kimiChina, id: _):
            SubscriptionLayoutConstants.kimiChinaRank

        case .api(kind: .kimiInternational, id: _):
            SubscriptionLayoutConstants.kimiInternationalRank

        case .api(kind: .commandCode, id: _):
            SubscriptionLayoutConstants.commandCodeRank

        case .ephemeral:
            SubscriptionLayoutConstants.ephemeralRank
        }
    }

    init?(token: String) {
        if token.hasPrefix("client:") {
            switch String(token.dropFirst("client:".count)) {
            case "codex":
                self = .client(.codex)

            case "opencode-go":
                self = .client(.openCode)

            default:
                return nil
            }
            return
        }
        if token.hasPrefix("api:") {
            let parts = token.dropFirst("api:".count).split(
                separator: ":",
                maxSplits: SubscriptionLayoutConstants.maximumSplitCount,
                omittingEmptySubsequences: true
            )
            guard parts.count == SubscriptionLayoutConstants.tokenPartCount,
                let kind = QuotaAPIKind(rawValue: String(parts[0])),
                let id = UUID(uuidString: String(parts[1]))
            else {
                return nil
            }
            self = .api(kind: kind, id: id)
            return
        }
        if token.hasPrefix("ephemeral:") {
            guard
                let id = UUID(
                    uuidString: String(token.dropFirst("ephemeral:".count))
                )
            else {
                return nil
            }
            self = .ephemeral(id)
            return
        }
        return nil
    }

    init?(connection: QuotaConnection) {
        switch connection.binding {
        case .client(let binding):
            self = .client(binding.kind)

        case .api(let binding):
            self = .api(kind: binding.kind, id: binding.key.id)

        case nil:
            return nil
        }
    }

    static func orderedInitial(
        _ initial: [(connection: QuotaConnection, isVisible: Bool)]
    ) -> [(connection: QuotaConnection, isVisible: Bool)] {
        initial.sorted { first, second in
            Self.defaultSort(first.connection, second.connection)
        }
    }

    static func defaultSort(_ first: QuotaConnection, _ second: QuotaConnection) -> Bool {
        let firstToken = Self(connection: first)
        let secondToken = Self(connection: second)
        let firstRank = firstToken?.defaultRank ?? SubscriptionLayoutConstants.ephemeralRank
        let secondRank = secondToken?.defaultRank ?? SubscriptionLayoutConstants.ephemeralRank
        if firstRank != secondRank {
            return firstRank < secondRank
        }
        let firstKey = firstToken?.token ?? first.id.uuidString
        let secondKey = secondToken?.token ?? second.id.uuidString
        if firstKey != secondKey {
            return firstKey < secondKey
        }
        return first.name < second.name
    }
}
