enum LocalHistorySource: String, CaseIterable, Sendable {
    case openCode = "OpenCode"
    case codex = "Codex"
    case kimiCode = "Kimi Code"

    var preferenceKey: String {
        switch self {
        case .openCode:
            "localOpenCodeSource"

        case .codex:
            "localCodexSource"

        case .kimiCode:
            "localKimiCodeSource"
        }
    }

    var client: RecordingClient {
        switch self {
        case .openCode:
            .openCode

        case .codex:
            .codex

        case .kimiCode:
            .kimiCode
        }
    }

    var selectionHint: String {
        switch self {
        case .openCode:
            "Add local SQLite databases. Their history stays on this Mac."

        case .codex:
            "Add local Codex homes containing sessions or archived_sessions."

        case .kimiCode:
            "Add local Kimi Code homes containing sessions."
        }
    }

    var settingsPrefix: String {
        switch self {
        case .openCode:
            "local-history"

        case .codex:
            "local-codex"

        case .kimiCode:
            "local-kimi"
        }
    }

    var settingsLocation: String {
        switch self {
        case .openCode:
            "local-database"

        case .codex:
            "codex-home"

        case .kimiCode:
            "kimi-home"
        }
    }
}
