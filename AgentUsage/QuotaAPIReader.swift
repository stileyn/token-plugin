import Foundation

struct QuotaAPIReader: Sendable {
    private let policy: QuotaHTTPPolicy
    private let maximumWindows: Int
    private let now: @Sendable () -> Date
    private let configuration: @Sendable () -> URLSessionConfiguration

    init(
        policy: QuotaHTTPPolicy,
        maximumWindows: Int,
        now: @escaping @Sendable () -> Date,
        configuration: @escaping @Sendable () -> URLSessionConfiguration
    ) {
        self.policy = policy
        self.maximumWindows = maximumWindows
        self.now = now
        self.configuration = configuration
    }

    private static func verify(_ identity: QuotaIdentity, expected: QuotaIdentity?) throws {
        guard expected.map({ $0 == identity }) ?? true else {
            throw QuotaFailure.authenticationRequired
        }
    }

    func read(_ binding: QuotaAPIBinding, expected: QuotaIdentity?) async throws -> QuotaReading {
        try Task.checkCancellation()
        let transaction = QuotaHTTPTransaction(
            policy: self.policy,
            configuration: self.configuration(),
            now: self.now
        )
        if let region = binding.kind.region {
            let before = try await self.kimiAccount(transaction, binding: binding, region: region)
            try Self.verify(before.identity, expected: expected)
            let usage = try await transaction.get(.kimiUsage(region), key: binding.key.value)
            let after = try await self.kimiAccount(transaction, binding: binding, region: region)
            return try KimiQuotaProtocol.reading(
                usage,
                before: before,
                after: after,
                observedAt: self.now(),
                maximumWindows: self.maximumWindows
            )
        }
        return try await self.commandCode(transaction, binding: binding, expected: expected)
    }

    func report(_ binding: QuotaAPIBinding, expected: QuotaIdentity?) async throws
        -> AccountReportReading {
        guard binding.kind == .commandCode else {
            throw QuotaFailure.unsupported
        }
        let transaction = QuotaHTTPTransaction(
            policy: self.policy,
            configuration: self.configuration(),
            now: self.now
        )
        let key = binding.key.value
        let before = try CommandCodeQuotaProtocol.account(
            await transaction.get(.commandAccount, key: key)
        )
        try Self.verify(before, expected: expected)
        guard let organization = before.workspaceID else {
            throw QuotaFailure.authenticationRequired
        }
        let summary = try await transaction.get(
            .commandUsageSummary(organization: organization),
            key: key
        )
        let after = try CommandCodeQuotaProtocol.account(
            await transaction.get(.commandAccount, key: key)
        )
        guard before == after else { throw QuotaFailure.authenticationRequired }
        return try CommandCodeReportProtocol.reading(
            summary,
            identity: before,
            observedAt: self.now(),
            now: self.now()
        )
    }

    private func kimiAccount(
        _ transaction: QuotaHTTPTransaction,
        binding: QuotaAPIBinding,
        region: KimiQuotaRegion
    ) async throws -> KimiQuotaAccount {
        let user = try await transaction.get(.kimiAccount(region), key: binding.key.value)
        let workspaces = try await transaction.get(.kimiWorkspaces(region), key: binding.key.value)
        return try KimiQuotaIdentity.decode(user: user, workspaces: workspaces, region: region)
    }

    private func commandCode(
        _ transaction: QuotaHTTPTransaction,
        binding: QuotaAPIBinding,
        expected: QuotaIdentity?
    ) async throws -> QuotaReading {
        let key = binding.key.value
        let before = try CommandCodeQuotaProtocol.account(
            await transaction.get(.commandAccount, key: key)
        )
        try Self.verify(before, expected: expected)
        guard let organization = before.workspaceID else {
            throw QuotaFailure.authenticationRequired
        }
        let subscription = try await self.collect(
            .commandSubscription(organization: organization),
            transaction: transaction,
            key: key
        )
        let credits = try await self.collect(
            .commandCredits(organization: organization),
            transaction: transaction,
            key: key
        )
        let after = try CommandCodeQuotaProtocol.account(
            await transaction.get(.commandAccount, key: key)
        )
        guard before == after else { throw QuotaFailure.authenticationRequired }
        do {
            return try CommandCodeQuotaProtocol.reading(
                credits: (try? credits.get()) ?? Data(),
                subscription: try? subscription.get(),
                identity: before,
                observedAt: self.now(),
                maximumWindows: self.maximumWindows
            )
        } catch {
            if case .failure(let failure) = credits { throw failure }
            if case .failure(let failure) = subscription { throw failure }
            throw error
        }
    }

    private func collect(
        _ route: QuotaHTTPRoute,
        transaction: QuotaHTTPTransaction,
        key: String
    ) async throws -> Result<Data, QuotaFailure> {
        do {
            return .success(try await transaction.get(route, key: key))
        } catch let failure as QuotaFailure {
            switch failure {
            case .offline, .unsupported, .invalidResponse:
                return .failure(failure)

            default:
                throw failure
            }
        }
    }
}
