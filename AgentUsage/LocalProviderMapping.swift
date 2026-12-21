import Foundation

enum LocalProviderAliasError: Error, Equatable, Sendable {
    case emptyIdentifier
    case invalidIdentifier
    case builtInIdentifier
    case duplicateIdentifier
    case invalidTarget
    case unsupportedVersion
    case invalidStorage

    var message: String {
        switch self {
        case .emptyIdentifier:
            "Enter an OpenCode provider ID"

        case .invalidIdentifier:
            "Use a printable OpenCode provider ID without whitespace (at most 128 bytes)"

        case .builtInIdentifier:
            "Built-in OpenCode provider IDs cannot be aliased"

        case .duplicateIdentifier:
            "This OpenCode provider ID already has an alias"

        case .invalidTarget:
            "Choose one of the existing providers"

        case .unsupportedVersion, .invalidStorage:
            "Saved provider aliases could not be read. Reset them before editing."
        }
    }
}

struct LocalProvider: Equatable, Hashable, Sendable {
    private enum Limits {
        static let maximumIdentifierBytes = 128
    }

    static let commandCode = Self(id: "command-code", name: "Command Code")
    static let openCodeGo = Self(id: "opencode-go", name: "OpenCode Go")
    static let openCode = Self(id: "opencode", name: "OpenCode")
    static let zai = Self(id: "zai-coding-plan", name: "Z.ai")
    static let kimiGlobal = Self(id: "kimi-code-plan-global", name: "Kimi Code Global")
    static let kimiChina = Self(id: "kimi-code-plan-cn", name: "Kimi Code China")

    static let aliasTargets: [Self] = [
        .commandCode, .openCodeGo, .openCode, .zai, .kimiGlobal, .kimiChina,
    ]
    static let builtInOpenCodeIDs: Set<String> = [
        "commandcode", "commandcode-plan", "command-code", "opencode-go", "opencode",
        "zai-coding-plan", "kimi-code-plan-global", "kimi-code-plan-cn",
    ]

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

    static func aliasTarget(withID id: String) -> Self? {
        Self.aliasTargets.first { $0.id == id }
    }

    static func isValidAliasIdentifier(_ identifier: String) -> Bool {
        guard !identifier.isEmpty,
            identifier.utf8.count <= Limits.maximumIdentifierBytes,
            !Self.builtInOpenCodeIDs.contains(identifier)
        else {
            return false
        }
        return identifier.unicodeScalars.allSatisfy { scalar in
            !scalar.properties.isWhitespace
                && !CharacterSet.controlCharacters.contains(scalar)
        }
    }
}

struct LocalProviderAlias: Equatable, Hashable, Sendable {
    let identifier: String
    let provider: LocalProvider

    init(identifier: String, provider: LocalProvider) throws {
        guard !identifier.isEmpty else {
            throw LocalProviderAliasError.emptyIdentifier
        }
        guard !LocalProvider.builtInOpenCodeIDs.contains(identifier) else {
            throw LocalProviderAliasError.builtInIdentifier
        }
        guard LocalProvider.isValidAliasIdentifier(identifier) else {
            throw LocalProviderAliasError.invalidIdentifier
        }
        guard LocalProvider.aliasTarget(withID: provider.id) == provider else {
            throw LocalProviderAliasError.invalidTarget
        }
        self.identifier = identifier
        self.provider = provider
    }
}

struct LocalProviderAliasRecord: Codable, Equatable, Sendable {
    private struct Entry: Codable {
        let identifier: String
        let providerID: String
    }

    private enum CodingKeys: CodingKey {
        case version
        case aliases
    }

    private static let currentVersion = 1
    let aliases: [LocalProviderAlias]

    init(aliases: [LocalProviderAlias]) throws {
        var identifiers: Set<String> = []
        for alias in aliases where !identifiers.insert(alias.identifier).inserted {
            throw LocalProviderAliasError.duplicateIdentifier
        }
        self.aliases = aliases.sorted { $0.identifier < $1.identifier }
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard try values.decode(Int.self, forKey: .version) == Self.currentVersion else {
            throw LocalProviderAliasError.unsupportedVersion
        }
        let entries = try values.decode([Entry].self, forKey: .aliases)
        let decodedAliases = try entries.map { entry in
            guard let provider = LocalProvider.aliasTarget(withID: entry.providerID) else {
                throw LocalProviderAliasError.invalidTarget
            }
            return try LocalProviderAlias(identifier: entry.identifier, provider: provider)
        }
        try self.init(aliases: decodedAliases)
    }

    func saving(identifier: String, provider: LocalProvider) throws -> Self {
        let alias = try LocalProviderAlias(identifier: identifier, provider: provider)
        return try Self(aliases: self.aliases.filter { $0.identifier != identifier } + [alias])
    }

    func removing(identifier: String) throws -> Self? {
        guard self.aliases.contains(where: { $0.identifier == identifier }) else {
            return nil
        }
        return try Self(aliases: self.aliases.filter { $0.identifier != identifier })
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(Self.currentVersion, forKey: .version)
        try values.encode(
            self.aliases.map { Entry(identifier: $0.identifier, providerID: $0.provider.id) },
            forKey: .aliases
        )
    }
}

struct LocalProviderAliasSave: Sendable {
    let identifier: String
    let provider: LocalProvider
}

enum LocalProviderAliasChange: Sendable {
    case save(LocalProviderAliasSave)
    case remove(identifier: String)
    case reset
}

struct LocalProviderMapping: Sendable {
    let customAliases: [String: LocalProvider]

    init(customAliases: [String: LocalProvider]) {
        self.customAliases = customAliases
    }

    init(aliases: [LocalProviderAlias]) {
        var values: [String: LocalProvider] = [:]
        for alias in aliases {
            values[alias.identifier] = alias.provider
        }
        self.customAliases = values
    }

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
