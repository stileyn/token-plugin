import Foundation

struct LocalDiscoveryLocation: Sendable {
    let source: LocalHistorySource
    let label: String
    let url: URL
}

struct LocalDiscoveryCollection: Sendable {
    let source: LocalHistorySource
    let label: String
    let root: URL
    let suffix: String

    func location(for profile: URL) -> LocalDiscoveryLocation {
        LocalDiscoveryLocation(
            source: self.source,
            label: self.label,
            url: profile.appendingPathComponent(self.suffix)
        )
    }
}

struct LocalDiscoveryLocations: Sendable {
    let home: URL
    let applicationSupport: URL

    var fixed: [LocalDiscoveryLocation] {
        [
            LocalDiscoveryLocation(
                source: .openCode,
                label: "OpenCode",
                url: self.home.appendingPathComponent(".local/share/opencode/opencode.db")
            ),
            LocalDiscoveryLocation(
                source: .codex,
                label: "Codex",
                url: self.home.appendingPathComponent(".codex")
            ),
            LocalDiscoveryLocation(
                source: .kimiCode,
                label: "Kimi Code",
                url: self.home.appendingPathComponent(".kimi-code")
            ),
            LocalDiscoveryLocation(
                source: .codex,
                label: "Orca legacy Codex",
                url: self.applicationSupport.appendingPathComponent("orca/codex-runtime-home/home")
            ),
        ]
    }

    var collections: [LocalDiscoveryCollection] {
        [
            LocalDiscoveryCollection(
                source: .codex,
                label: "Orca Codex profile",
                root: self.applicationSupport.appendingPathComponent("orca/codex-accounts"),
                suffix: "home"
            ),
            LocalDiscoveryCollection(
                source: .openCode,
                label: "Orca OpenCode profile",
                root: self.applicationSupport.appendingPathComponent(
                    "orca/managed-data-accounts/opencode"
                ),
                suffix: "data/opencode/opencode.db"
            ),
        ]
    }
}
