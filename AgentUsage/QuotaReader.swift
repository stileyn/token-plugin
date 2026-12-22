import Foundation

actor QuotaReader {
    let secrets: QuotaSecretStore
    private let preparation: @Sendable (QuotaSetupRequest) async throws -> QuotaPrepared
    private let fetch: @Sendable (QuotaConnection) async throws -> QuotaReading
    private let report: @Sendable (QuotaConnection) async throws -> AccountReportReading

    init(
        prepare: @escaping @Sendable (QuotaSetupRequest) async throws -> QuotaPrepared,
        fetch: @escaping @Sendable (QuotaConnection) async throws -> QuotaReading,
        secrets: QuotaSecretStore,
        report: @escaping @Sendable (QuotaConnection) async throws -> AccountReportReading
    ) {
        self.preparation = prepare
        self.fetch = fetch
        self.secrets = secrets
        self.report = report
    }

    func prepare(_ request: QuotaSetupRequest) async throws -> QuotaPrepared {
        try Task.checkCancellation()
        let input: QuotaSetupRequest
        if case .saved(let entry) = request {
            guard !entry.cleanupOnly else { throw QuotaSecretFailure.unavailable }
            let key = try await self.secrets.read(entry)
            try Task.checkCancellation()
            guard key.id == entry.id else { throw QuotaSecretFailure.unavailable }
            input = .api(QuotaAPIBinding(kind: entry.kind, key: key))
        } else {
            input = request
        }
        var result = try await self.preparation(input)
        try Task.checkCancellation()
        result.savedKey = request.savedKey
        return result
    }

    func read(_ connection: QuotaConnection) async -> Result<QuotaReading, QuotaFailure> {
        do {
            try Task.checkCancellation()
            let result = try await self.fetch(connection)
            try Task.checkCancellation()
            return .success(result)
        } catch {
            return .failure(error as? QuotaFailure ?? .invalidResponse)
        }
    }

    func readReport(_ connection: QuotaConnection) async
        -> Result<AccountReportReading, QuotaFailure> {
        do {
            try Task.checkCancellation()
            let result = try await self.report(connection)
            try Task.checkCancellation()
            return .success(result)
        } catch {
            return .failure(error as? QuotaFailure ?? .invalidResponse)
        }
    }
}
