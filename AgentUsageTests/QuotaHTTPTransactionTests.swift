import Foundation
import XCTest

final class QuotaHTTPTransactionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testFixedDestinationsExactScopeAndNoAmbientCredentials() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpAdditionalHeaders = ["Cookie": "synthetic", "X-Unrelated": "synthetic"]
        configuration.protocolClasses = [QuotaHTTPFixture.self]
        QuotaHTTPFixture.reset([self.response(200, body: "{}")])
        let transaction = QuotaHTTPTransaction(
            policy: .standard,
            configuration: configuration,
            now: Date.init
        )
        _ = try await transaction.get(
            .commandCredits(organization: "test+space&value=%2B"),
            key: "fixture-key"
        )
        let request = try XCTUnwrap(QuotaHTTPFixture.requests.first)
        let components = try XCTUnwrap(
            request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        )
        XCTAssertEqual(components.host, "api.commandcode.ai")
        XCTAssertEqual(components.path, "/v1/billing/credits")
        XCTAssertEqual(
            components.queryItems,
            [URLQueryItem(name: "orgId", value: "test+space&value=%2B")]
        )
        XCTAssertEqual(components.percentEncodedQuery, "orgId=test%2Bspace%26value%3D%252B")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-key")
        XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
        XCTAssertNil(request.value(forHTTPHeaderField: "X-Unrelated"))
        XCTAssertNil(configuration.urlCredentialStorage)
        XCTAssertNil(configuration.httpCookieStorage)
        XCTAssertNil(configuration.urlCache)
        XCTAssertFalse(configuration.httpShouldSetCookies)
        XCTAssertEqual(try QuotaHTTPRoute.kimiUsage(.china).url().host, "api.kimi.com")
        XCTAssertEqual(try QuotaHTTPRoute.kimiAccount(.international).url().host, "api.kimi.ai")
    }

    func testResponseAndAggregateStreamingBounds() async throws {
        let policy = QuotaHTTPPolicy(timeout: .seconds(2), maximumBytes: 4, retryDelay: .seconds(1))
        let transaction = self.transaction(
            [self.response(200, body: "123"), self.response(200, body: "45")],
            policy: policy
        )
        let first = try await transaction.get(.commandAccount, key: "fixture-key")
        XCTAssertEqual(first, Data("123".utf8))
        do {
            _ = try await transaction.get(.commandAccount, key: "fixture-key")
            XCTFail("Aggregate byte bound was not enforced")
        } catch { XCTAssertEqual(error as? QuotaFailure, .invalidResponse) }
        let oversized = self.transaction([self.response(200, body: "12345")], policy: policy)
        do {
            _ = try await oversized.get(.commandAccount, key: "fixture-key")
            XCTFail("Streaming byte bound was not enforced")
        } catch { XCTAssertEqual(error as? QuotaFailure, .invalidResponse) }
    }

    func testRedirectDoesNotReceiveKeyOrFollowDestination() async throws {
        let destination = try XCTUnwrap(URL(string: "https://example.invalid/blocked"))
        let transaction = self.transaction(
            [
                QuotaHTTPFixtureResponse(
                    status: 302,
                    body: Data(),
                    headers: ["Location": destination.absoluteString],
                    finishes: true,
                    redirect: destination
                )
            ],
            policy: .standard
        )
        do {
            _ = try await transaction.get(.commandAccount, key: "fixture-key")
            XCTFail("Redirect accepted")
        } catch { XCTAssertEqual(error as? QuotaFailure, .invalidResponse) }
        XCTAssertEqual(QuotaHTTPFixture.requests.count, 1)
        XCTAssertEqual(QuotaHTTPFixture.requests.first?.url?.host, "api.commandcode.ai")
    }

    func testFailuresAreTypedAndNeverContainResponseBody() async {
        for (status, expected) in [
            (401, QuotaFailure.authenticationRequired), (403, .authenticationRequired),
            (404, .unsupported), (500, .offline),
        ] {
            let transaction = self.transaction(
                [self.response(status, body: "synthetic-private-body")],
                policy: .standard
            )
            do {
                _ = try await transaction.get(.commandAccount, key: "fixture-key")
                XCTFail("Failure accepted")
            } catch {
                XCTAssertEqual(error as? QuotaFailure, expected)
                XCTAssertFalse(String(describing: error).contains("synthetic-private-body"))
            }
        }
        let policy = QuotaHTTPPolicy.standard
        XCTAssertEqual(
            policy.failure(status: 429, retryAfter: "120", now: self.now),
            .rateLimited(retryAt: self.now.addingTimeInterval(120))
        )
        XCTAssertEqual(
            policy.failure(status: 429, retryAfter: "invalid", now: self.now),
            .rateLimited(retryAt: self.now.addingTimeInterval(policy.retryDelay / .seconds(1)))
        )
    }

    func testCancellationAndWholeTransactionDeadlineStopStalledBody() async throws {
        let stall = QuotaHTTPFixtureResponse(
            status: 200,
            body: Data(),
            headers: [:],
            finishes: false,
            redirect: nil
        )
        let transaction = self.transaction([stall], policy: .standard)
        let task = Task { try await transaction.get(.commandAccount, key: "fixture-key") }
        let deadline = ContinuousClock.now.advanced(by: QuotaRefreshPolicy.standard.timeout)
        while QuotaHTTPFixture.requests.isEmpty {
            guard ContinuousClock.now < deadline else { throw LocalHistoryTestSetupError.timeout }
            try await Task.sleep(for: .milliseconds(1))
        }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Cancellation ignored")
        } catch { XCTAssertTrue(error is CancellationError) }
        let bounded = self.transaction(
            [stall],
            policy: QuotaHTTPPolicy(
                timeout: .milliseconds(50),
                maximumBytes: 4,
                retryDelay: .seconds(1)
            )
        )
        do {
            _ = try await bounded.get(.commandAccount, key: "fixture-key")
            XCTFail("Stalled response exceeded deadline")
        } catch { XCTAssertEqual(error as? QuotaFailure, .timedOut) }
        XCTAssertGreaterThan(QuotaHTTPFixture.stops, 0)
    }

    func testInvalidKeyAndMissingScopeDoNotDispatch() async throws {
        let transaction = self.transaction([], policy: .standard)
        for key in ["", " ", "fixture\r\nheader"] {
            do {
                _ = try await transaction.get(.commandAccount, key: key)
                XCTFail("Invalid key accepted")
            } catch { XCTAssertEqual(error as? QuotaFailure, .authenticationRequired) }
        }
        XCTAssertThrowsError(try QuotaHTTPRoute.commandCredits(organization: " ").url())
        XCTAssertTrue(QuotaHTTPFixture.requests.isEmpty)
    }

    private func transaction(
        _ responses: [QuotaHTTPFixtureResponse],
        policy: QuotaHTTPPolicy
    ) -> QuotaHTTPTransaction {
        QuotaHTTPFixture.reset(responses)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [QuotaHTTPFixture.self]
        return QuotaHTTPTransaction(policy: policy, configuration: configuration, now: Date.init)
    }

    private func response(_ status: Int, body: String) -> QuotaHTTPFixtureResponse {
        QuotaHTTPFixtureResponse(
            status: status,
            body: Data(body.utf8),
            headers: [:],
            finishes: true,
            redirect: nil
        )
    }
}
