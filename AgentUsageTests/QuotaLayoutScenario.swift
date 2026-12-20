import Foundation

@MainActor
struct QuotaLayoutScenario {
    let kimi: QuotaConnection
    let command: QuotaConnection
    let kimiToken: String
    let commandToken: String

    static func install(_ fixture: QuotaTestFixture) async throws -> Self {
        let kimiConnection = try QuotaLayoutTestSupport.apiConnection(
            kind: .kimiChina,
            account: "kimi-account"
        )
        let commandConnection = try QuotaLayoutTestSupport.apiConnection(
            kind: .commandCode,
            account: "command-account"
        )
        guard fixture.quota.restore(kimiConnection),
            fixture.quota.restore(commandConnection)
        else {
            throw LocalHistoryTestSetupError.missingStore
        }
        let savedKimi = try QuotaLayoutTestSupport.token(kimiConnection)
        let savedCommand = try QuotaLayoutTestSupport.token(commandConnection)
        guard fixture.quota.setEnabled(true, id: kimiConnection.id),
            fixture.quota.setEnabled(true, id: commandConnection.id)
        else {
            throw LocalHistoryTestSetupError.missingStore
        }
        try await QuotaLayoutTestSupport.completeReadings(
            fixture,
            kimi: kimiConnection,
            command: commandConnection
        )
        return Self(
            kimi: kimiConnection,
            command: commandConnection,
            kimiToken: savedKimi,
            commandToken: savedCommand
        )
    }

    static func fourBlockTokens(
        _ fixture: QuotaTestFixture
    ) throws -> (codex: String, openCode: String) {
        let client = try QuotaCLITestContext("layout-client")
        defer { try? FileManager.default.removeItem(at: client.directory) }
        let executable = try TrustedQuotaExecutable.select(
            client.executable,
            maximumBytes: Int.max
        )
        let codex = try QuotaLayoutTestSupport.clientConnection(
            kind: .codex,
            executable: executable,
            account: "codex"
        )
        let openCode = try QuotaLayoutTestSupport.clientConnection(
            kind: .openCode,
            executable: executable,
            account: "opencode"
        )
        guard fixture.quota.restore(codex), fixture.quota.restore(openCode) else {
            throw LocalHistoryTestSetupError.missingStore
        }
        return (
            try QuotaLayoutTestSupport.token(codex),
            try QuotaLayoutTestSupport.token(openCode)
        )
    }
}
