enum LocalHistorySource: String, CaseIterable, Sendable {
    case openCode = "OpenCode"
    case codex = "Codex"

    var preferenceKey: String {
        switch self {
        case .openCode:
            "localOpenCodeSource"

        case .codex:
            "localCodexSource"
        }
    }
}
