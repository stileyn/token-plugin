import Foundation
import os

struct QuotaCLIReader: Sendable {
    let policy: QuotaRefreshPolicy
    let processPolicy: QuotaProcessPolicy
    let now: @Sendable () -> Date

    private static func version(_ binding: QuotaCLIBinding, budget: QuotaProcessBudget) throws {
        let session = try QuotaProcessSession(
            executable: binding.executable,
            arguments: ["--version"],
            directory: binding.directory.url,
            budget: budget
        )
        defer { session.close() }
        let data = try session.document()
        let expected =
            binding.kind == .codex ? "codex-cli " + binding.kind.version : binding.kind.version
        guard let version = String(data: data, encoding: .utf8),
            version.trimmingCharacters(in: .whitespacesAndNewlines) == expected
        else { throw QuotaFailure.unsupported }
    }

    func prepare(_ url: URL, kind: QuotaClientKind) async throws -> QuotaPrepared {
        try await self.execute { budget in
            let executable = try TrustedQuotaExecutable.select(
                url,
                maximumBytes: self.processPolicy.maximumExecutableBytes
            )
            let directory = try QuotaClientDirectory()
            let binding = QuotaCLIBinding(
                kind: kind,
                executable: executable,
                directory: directory,
                serviceID: nil
            )
            try Self.version(binding, budget: budget)
            return try self.transaction(binding, expected: nil, budget: budget)
        }
    }

    func read(_ binding: QuotaCLIBinding, expected: QuotaIdentity) async throws -> QuotaReading {
        try await self.execute { budget in
            guard binding.kind != .openCode || binding.serviceID != nil else {
                throw QuotaFailure.authenticationRequired
            }
            return try self.transaction(binding, expected: expected, budget: budget).reading
        }
    }

    func report(_ binding: QuotaCLIBinding, expected: QuotaIdentity) async throws
        -> AccountReportReading {
        guard binding.kind == .codex else {
            throw QuotaFailure.unsupported
        }
        return try await self.execute { budget in
            let session = try QuotaProcessSession(
                executable: binding.executable,
                arguments: ["app-server"],
                directory: binding.directory.url,
                budget: budget
            )
            defer { session.close() }
            let rpc = QuotaCodexRPC(session: session)
            try rpc.initialize()
            let before = try rpc.account()
            guard expected == before.identity else {
                throw QuotaFailure.authenticationRequired
            }
            let usage = try rpc.usage()
            let after = try rpc.account()
            guard before == after else { throw QuotaFailure.authenticationRequired }
            let reading = try CodexReportProtocol.reading(
                usage,
                identity: before.identity,
                observedAt: self.now(),
                now: self.now()
            )
            try session.finish()
            return reading
        }
    }

    private func execute<Value: Sendable>(
        _ operation: @escaping @Sendable (QuotaProcessBudget) throws -> Value
    ) async throws -> Value {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        let deadline = ContinuousClock.now.advanced(by: self.policy.timeout)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    let budget = QuotaProcessBudget(
                        policy: self.processPolicy,
                        deadline: deadline,
                        cancellation: cancelled
                    )
                    do {
                        try budget.check()
                        let value = try operation(budget)
                        try budget.check()
                        continuation.resume(returning: value)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            cancelled.withLock { $0 = true }
        }
    }

    private func transaction(
        _ binding: QuotaCLIBinding,
        expected: QuotaIdentity?,
        budget: QuotaProcessBudget
    ) throws -> QuotaPrepared {
        switch binding.kind {
        case .codex:
            return try self.codex(binding, expected: expected, budget: budget)

        case .openCode:
            return try self.openCode(binding, expected: expected, budget: budget)
        }
    }

    private func codex(
        _ binding: QuotaCLIBinding,
        expected: QuotaIdentity?,
        budget: QuotaProcessBudget
    ) throws -> QuotaPrepared {
        let session = try QuotaProcessSession(
            executable: binding.executable,
            arguments: ["app-server"],
            directory: binding.directory.url,
            budget: budget
        )
        defer { session.close() }
        let rpc = QuotaCodexRPC(session: session)
        try rpc.initialize()
        let before = try rpc.account()
        guard expected.map({ $0 == before.identity }) ?? true else {
            throw QuotaFailure.authenticationRequired
        }
        let limits = try rpc.limits()
        let after = try rpc.account()
        let reading = try CodexQuotaProtocol.reading(
            limits,
            before: before,
            after: after,
            observedAt: self.now(),
            maximumWindows: self.policy.maximumWindows
        )
        try session.finish()
        return QuotaPrepared(binding: .client(binding), reading: reading)
    }

    private func openCode(
        _ binding: QuotaCLIBinding,
        expected: QuotaIdentity?,
        budget: QuotaProcessBudget
    ) throws -> QuotaPrepared {
        let service = try self.server(binding, budget: budget, pinned: binding.serviceID)
        let before = try OpenCodeGoQuotaProtocol.connection(
            self.query("/api/integration/opencode", binding: binding, budget: budget),
            directory: binding.directory.url
        )
        guard
            expected.map({ $0.accountID == before.credentialID && $0.providerID == "opencode-go" })
                ?? true
        else { throw QuotaFailure.authenticationRequired }
        let limits = try self.query(
            "/api/experimental/usage/limits",
            binding: binding,
            budget: budget
        )
        let identity = try OpenCodeGoQuotaProtocol.identity(
            limits,
            connection: before,
            expected: expected
        )
        let after = try OpenCodeGoQuotaProtocol.connection(
            self.query("/api/integration/opencode", binding: binding, budget: budget),
            directory: binding.directory.url
        )
        guard before == after else { throw QuotaFailure.authenticationRequired }
        _ = try self.server(binding, budget: budget, pinned: service)
        let reading = try OpenCodeGoQuotaProtocol.reading(
            limits,
            identity: identity,
            observedAt: self.now(),
            maximumWindows: self.policy.maximumWindows
        )
        return QuotaPrepared(
            binding: .client(
                QuotaCLIBinding(
                    kind: binding.kind,
                    executable: binding.executable,
                    directory: binding.directory,
                    serviceID: service
                )
            ),
            reading: reading
        )
    }

    private func server(
        _ binding: QuotaCLIBinding,
        budget: QuotaProcessBudget,
        pinned: Int32?
    ) throws -> Int32 {
        let data = try self.query("/api/info", binding: binding, budget: budget)
        let identifier: Int32
        do { identifier = try OpenCodeGoQuotaProtocol.service(data) } catch {
            throw pinned == nil ? QuotaFailure.unsupported : QuotaFailure.authenticationRequired
        }
        guard pinned.map({ $0 == identifier }) ?? true else {
            throw QuotaFailure.authenticationRequired
        }
        return identifier
    }

    private func query(
        _ path: String,
        binding: QuotaCLIBinding,
        budget: QuotaProcessBudget
    ) throws -> Data {
        var components = URLComponents()
        components.path = path
        if path != "/api/info" {
            components.queryItems = [
                URLQueryItem(name: "location[directory]", value: binding.directory.url.path)
            ]
        }
        guard let route = components.string else { throw QuotaFailure.invalidResponse }
        let session = try QuotaProcessSession(
            executable: binding.executable,
            arguments: ["api", "get", route],
            directory: binding.directory.url,
            budget: budget
        )
        defer { session.close() }
        return try session.document()
    }
}
