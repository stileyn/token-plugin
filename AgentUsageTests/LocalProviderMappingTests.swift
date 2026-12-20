import Foundation
import Testing

struct LocalProviderMappingTests {
    @Test
    func commandAliasesDescribeOneRouteWithoutAPlanOrCLI() {
        let mapping = LocalProviderMapping(customAliases: [:])
        for identifier in ["commandcode", "commandcode-plan", "command-code"] {
            #expect(mapping.provider(for: identifier, client: .openCode) == .commandCode)
        }
        #expect(mapping.provider(for: "opencode-go", client: .openCode) == .openCodeGo)
        #expect(mapping.provider(for: "opencode", client: .openCode) == .openCode)
        #expect(LocalProvider.commandCode != .openCodeGo)
    }

    @Test
    func serviceRoutingNeverDependsOnAModelFamily() {
        let mapping = LocalProviderMapping(customAliases: [:])
        #expect(mapping.provider(for: "zai-coding-plan", client: .openCode) == .zai)
        #expect(mapping.provider(for: "kimi-code-plan-global", client: .openCode) == .kimiGlobal)
        #expect(mapping.provider(for: "kimi-code-plan-cn", client: .openCode) == .kimiChina)
        let unknown = mapping.provider(for: "custom-glm", client: .openCode)
        #expect(unknown.id == "custom-glm")
        #expect(unknown.name == "Unassigned provider · custom-glm")
        #expect(mapping.provider(for: nil, client: .openCode).name == "Unknown provider")
    }

    @Test
    func aliasConfigurationIsExplicitAndCanBeReplaced() {
        let first = LocalProviderMapping(customAliases: ["private-route": .commandCode])
        let edited = LocalProviderMapping(customAliases: ["private-route": .openCodeGo])
        #expect(first.provider(for: "private-route", client: .openCode) == .commandCode)
        #expect(edited.provider(for: "private-route", client: .openCode) == .openCodeGo)
    }
    @Test
    func aliasesCannotOverrideBuiltInsOrOtherClients() {
        let mapping = LocalProviderMapping(
            customAliases: ["opencode-go": .commandCode, "custom": .commandCode]
        )
        #expect(mapping.provider(for: "opencode-go", client: .openCode) == .openCodeGo)
        #expect(
            mapping.provider(for: "custom", client: .codex)
                == LocalProvider(id: "custom", name: "custom"))
    }

    @Test
    func aliasRecordsValidateCanonicalTargetsAndRoundTrip() throws {
        let alias = try LocalProviderAlias(identifier: "private-route", provider: .commandCode)
        let record = try LocalProviderAliasRecord(aliases: [alias])
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(LocalProviderAliasRecord.self, from: data)
        #expect(decoded == record)
        #expect(decoded.aliases == [alias])
        let storedObject = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let storedKeys: [String]
        if let storedObject {
            storedKeys = Array(storedObject.keys)
        } else {
            storedKeys = []
        }
        #expect(Set(storedKeys) == ["version", "aliases"])
        let mapped = LocalProviderMapping(aliases: record.aliases)
        #expect(mapped.provider(for: "private-route", client: .openCode) == .commandCode)
    }

    @Test
    func aliasRecordsRejectInvalidIdentifiersTargetsAndEncodings() throws {
        let alias = try LocalProviderAlias(identifier: "private-route", provider: .commandCode)
        let longIdentifier = String(repeating: "a", count: 129)
        let missingProvider = LocalProvider(id: "missing", name: "Missing")
        let missingFlagged = LocalProvider(id: "missing", name: "Missing", isMissing: true)
        #expect(throws: LocalProviderAliasError.emptyIdentifier) {
            try LocalProviderAlias(identifier: "", provider: .openCodeGo)
        }
        #expect(throws: LocalProviderAliasError.invalidIdentifier) {
            try LocalProviderAlias(identifier: "private route", provider: .openCodeGo)
        }
        #expect(throws: LocalProviderAliasError.invalidIdentifier) {
            try LocalProviderAlias(identifier: longIdentifier, provider: .openCodeGo)
        }
        #expect(throws: LocalProviderAliasError.builtInIdentifier) {
            try LocalProviderAlias(identifier: "opencode-go", provider: .commandCode)
        }
        #expect(throws: LocalProviderAliasError.invalidTarget) {
            try LocalProviderAlias(identifier: "private-route", provider: missingProvider)
        }
        #expect(throws: LocalProviderAliasError.invalidTarget) {
            try LocalProviderAlias(identifier: "private-route", provider: missingFlagged)
        }
        #expect(throws: LocalProviderAliasError.duplicateIdentifier) {
            try LocalProviderAliasRecord(aliases: [alias, alias])
        }
        for json in [
            "{\"version\":2,\"aliases\":[]}",
            "{\"version\":1,\"aliases\":[{\"identifier\":\"opencode-go\",\"providerID\":\"command-code\"}]}",
            "{\"version\":1,\"aliases\":[{\"identifier\":\"custom\",\"providerID\":\"missing\"}]}",
            "not json",
        ] {
            #expect(throws: (any Error).self) {
                try JSONDecoder().decode(
                    LocalProviderAliasRecord.self,
                    from: Data(json.utf8)
                )
            }
        }
    }
}
