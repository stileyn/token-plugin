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
}
