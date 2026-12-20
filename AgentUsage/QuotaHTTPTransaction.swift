import Foundation

final class QuotaHTTPDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest _: URLRequest,
        completionHandler: @Sendable (URLRequest?) -> Void
    ) {
        task.cancel()
        completionHandler(nil)
    }

    func urlSession(
        _: URLSession,
        task _: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler:
            @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let disposition: URLSession.AuthChallengeDisposition =
            challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
            ? .performDefaultHandling : .cancelAuthenticationChallenge
        completionHandler(disposition, nil)
    }
}

actor QuotaHTTPTransaction {
    private static let keyByteRange: ClosedRange<UInt8> = 33...126
    private let session: URLSession
    private let deadline: ContinuousClock.Instant
    private let policy: QuotaHTTPPolicy
    private let now: @Sendable () -> Date
    private let timeout: Task<Void, Never>
    private var receivedBytes = 0

    init(
        policy: QuotaHTTPPolicy,
        configuration: URLSessionConfiguration,
        now: @escaping @Sendable () -> Date
    ) {
        precondition(policy.isValid)
        precondition(configuration.identifier == nil)
        configuration.httpAdditionalHeaders = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForResource = policy.timeout / .seconds(1)
        let client = URLSession(
            configuration: configuration,
            delegate: QuotaHTTPDelegate(),
            delegateQueue: nil
        )
        let cutoff = ContinuousClock.now.advanced(by: policy.timeout)
        self.session = client
        self.deadline = cutoff
        self.policy = policy
        self.now = now
        self.timeout = Task {
            do { try await Task.sleep(until: cutoff, clock: .continuous) } catch { return }
            client.invalidateAndCancel()
        }
    }

    func get(_ route: QuotaHTTPRoute, key: String) async throws -> Data {
        try self.check()
        guard !key.isEmpty, key.utf8.allSatisfy({ Self.keyByteRange.contains($0) }) else {
            throw QuotaFailure.authenticationRequired
        }
        let url = try route.url()
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = ContinuousClock.now.duration(to: self.deadline) / .seconds(1)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (bytes, response) = try await self.session.bytes(for: request)
            defer { bytes.task.cancel() }
            try self.check()
            guard let http = response as? HTTPURLResponse, http.url == url else {
                throw QuotaFailure.invalidResponse
            }
            if let failure = self.policy.failure(
                status: http.statusCode,
                retryAfter: http.value(forHTTPHeaderField: "Retry-After"),
                now: self.now()
            ) {
                throw failure
            }
            return try await self.consume(bytes, expected: response.expectedContentLength)
        } catch {
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            if let failure = error as? QuotaFailure { throw failure }
            if ContinuousClock.now >= self.deadline { throw QuotaFailure.timedOut }
            if (error as? URLError)?.code == .cancelled { throw QuotaFailure.invalidResponse }
            throw (error as? URLError)?.code == .timedOut
                ? QuotaFailure.timedOut : QuotaFailure.offline
        }
    }

    private func consume(_ bytes: URLSession.AsyncBytes, expected: Int64) async throws -> Data {
        guard expected <= Int64(self.policy.maximumBytes - self.receivedBytes) else {
            throw QuotaFailure.invalidResponse
        }
        var data = Data()
        for try await byte in bytes {
            try self.check()
            guard self.receivedBytes < self.policy.maximumBytes else {
                throw QuotaFailure.invalidResponse
            }
            self.receivedBytes += 1
            data.append(byte)
        }
        try self.check()
        return data
    }

    private func check() throws {
        try Task.checkCancellation()
        guard ContinuousClock.now < self.deadline else { throw QuotaFailure.timedOut }
    }

    deinit {
        self.timeout.cancel()
        self.session.invalidateAndCancel()
    }
}
