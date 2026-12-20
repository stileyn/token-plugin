import Foundation

actor QuotaReader {
    private let preparation: @Sendable (URL, QuotaClientKind) async throws -> QuotaCLIPrepared
    private let fetch: @Sendable (QuotaConnection) async throws -> QuotaReading

    init(
        prepare: @escaping @Sendable (URL, QuotaClientKind) async throws -> QuotaCLIPrepared,
        fetch: @escaping @Sendable (QuotaConnection) async throws -> QuotaReading
    ) {
        self.preparation = prepare
        self.fetch = fetch
    }

    func prepare(_ url: URL, kind: QuotaClientKind) async throws -> QuotaCLIPrepared {
        try Task.checkCancellation()
        let result = try await self.preparation(url, kind)
        try Task.checkCancellation()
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
}
