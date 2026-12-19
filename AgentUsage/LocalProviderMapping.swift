struct LocalProvider: Equatable, Hashable, Sendable {
    static let commandCode = Self(id: "command-code", name: "Command Code")
    static let openCodeGo = Self(id: "opencode-go", name: "OpenCode Go")
    static let openCode = Self(id: "opencode", name: "OpenCode")
    static let zai = Self(id: "zai-coding-plan", name: "Z.ai")
    static let kimiGlobal = Self(id: "kimi-code-plan-global", name: "Kimi Code Global")
    static let kimiChina = Self(id: "kimi-code-plan-cn", name: "Kimi Code China")

    let id: String
    let name: String
    let isMissing: Bool

    var stableID: String {
        self.isMissing ? "missing" : "known:\(self.id)"
    }

    init(id: String, name: String) {
        self.init(id: id, name: name, isMissing: false)
    }

    init(id: String, name: String, isMissing: Bool) {
        self.id = id
        self.name = name
        self.isMissing = isMissing
    }
}

struct LocalProviderMapping: Sendable {
    let customAliases: [String: LocalProvider]

    func provider(for identifier: String?, client: RecordingClient) -> LocalProvider {
        guard let identifier, !identifier.isEmpty else {
            return LocalProvider(id: "unknown", name: "Unknown provider", isMissing: true)
        }
        guard client == .openCode else {
            return LocalProvider(id: identifier, name: identifier)
        }
        switch identifier {
        case "commandcode", "commandcode-plan", "command-code":
            return .commandCode

        case "opencode-go":
            return .openCodeGo

        case "opencode":
            return .openCode

        case "zai-coding-plan":
            return .zai

        case "kimi-code-plan-global":
            return .kimiGlobal

        case "kimi-code-plan-cn":
            return .kimiChina

        default:
            return self.customAliases[identifier]
                ?? LocalProvider(id: identifier, name: "Unassigned provider · \(identifier)")
        }
    }
}
