actor QuotaReader {
    private let fetch: @Sendable (QuotaConnection) async throws -> QuotaReading

    init(fetch: @escaping @Sendable (QuotaConnection) async throws -> QuotaReading) {
        self.fetch = fetch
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
}
