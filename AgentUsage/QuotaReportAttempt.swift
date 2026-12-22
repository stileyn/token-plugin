import Foundation

struct QuotaReportAttempt {
    let id: UUID
    let generation: UUID
    let read: Task<Void, Never>
    private(set) var isValid = true

    @MainActor
    init(
        connection: QuotaConnectionState,
        reader: QuotaReader,
        notify: @escaping @MainActor (
            UUID,
            Result<AccountReportReading, QuotaFailure>
        ) -> Void
    ) {
        let token = UUID()
        self.id = token
        self.generation = connection.generation
        self.read = Task { notify(token, await reader.readReport(connection.connection)) }
    }

    func cancel() {
        self.read.cancel()
    }

    mutating func retire() {
        self.isValid = false
        self.cancel()
    }
}
