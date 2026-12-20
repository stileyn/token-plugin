import Foundation
import XCTest

final class QuotaAPIReaderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testKimiReadsOnlyExplicitRegionAndVerifiedCurrentWorkspace() async throws {
        let account = try self.response([
            "user_id": "synthetic-user", "user_level_name": "Synthetic plan",
        ])
        let spaces = try self.response(["workspaces": [["type": "personal", "current": true]]])
        let usage = try self.response([
            "usages": [
                "limit_5h": ["used_ratio": 0.2], "limit_month_total": ["used_ratio": 0.25],
            ]
        ])
        QuotaHTTPFixture.reset([account, spaces, usage, account, spaces])
        let reader = self.reader()
        XCTAssertTrue(QuotaHTTPFixture.requests.isEmpty)
        let binding = try self.binding(.kimiInternational)
        let reading = try await reader.read(binding, expected: nil)
        XCTAssertEqual(reading.windows.map(\.usedPercent), [20, 25])
        XCTAssertEqual(reading.identity.workspaceID, "global/personal")
        XCTAssertEqual(
            QuotaHTTPFixture.requests.map { $0.url?.host },
            Array(repeating: "api.kimi.ai", count: 5)
        )
        XCTAssertEqual(
            QuotaHTTPFixture.requests.map { $0.url?.path },
            [
                "/coding/v1/me", "/coding/v1/workspaces", "/coding/v1/usages", "/coding/v1/me",
                "/coding/v1/workspaces",
            ]
        )
    }

    func testUnverifiedOrChangedInitialIdentityStopsBeforeLimits() async throws {
        let binding = try self.binding(.commandCode)
        let account = try self.commandAccount("synthetic-org")
        let expected = try QuotaIdentity(
            providerID: "commandcode",
            accountID: "other-user",
            workspaceID: "synthetic-org"
        )
        QuotaHTTPFixture.reset([account])
        do {
            _ = try await self.reader().read(binding, expected: expected)
            XCTFail("Changed initial account accepted")
        } catch { XCTAssertEqual(error as? QuotaFailure, .authenticationRequired) }
        XCTAssertEqual(QuotaHTTPFixture.requests.count, 1)
        QuotaHTTPFixture.reset([
            try self.response(["user_id": "synthetic-user"]),
            try self.response(["workspaces": [["type": "personal", "current": false]]]),
        ])
        do {
            _ = try await self.reader().read(self.binding(.kimiChina), expected: nil)
            XCTFail("Unverified workspace accepted")
        } catch { XCTAssertEqual(error as? QuotaFailure, .authenticationRequired) }
        XCTAssertEqual(QuotaHTTPFixture.requests.count, 2)
        XCTAssertTrue(QuotaHTTPFixture.requests.allSatisfy { $0.url?.host == "api.kimi.com" })
    }

    func testAfterIdentityChangeWinsOverMalformedQuotaPayload() async throws {
        QuotaHTTPFixture.reset([
            try self.commandAccount("synthetic-org"), self.subscription(),
            try self.response(["windowLimits": ["limited": true, "fiveHour": false]]),
            try self.commandAccount("other-org"),
        ])
        do {
            _ = try await self.reader().read(self.binding(.commandCode), expected: nil)
            XCTFail("Changed final account accepted")
        } catch { XCTAssertEqual(error as? QuotaFailure, .authenticationRequired) }
        XCTAssertEqual(QuotaHTTPFixture.requests.count, 4)
        for request in QuotaHTTPFixture.requests.dropFirst().dropLast() {
            let components = try XCTUnwrap(
                request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
            )
            XCTAssertEqual(
                components.queryItems,
                [URLQueryItem(name: "orgId", value: "synthetic-org")]
            )
        }
    }

    func testSecondSubscriptionFailureCannotReusePlanOrDateWithSameKey() async throws {
        let account = try self.commandAccount("synthetic-org")
        let credits = try self.response([
            "windowLimits": ["limited": true, "fiveHour": ["used": 2, "cap": 10]]
        ])
        QuotaHTTPFixture.reset([account, self.subscription(), credits, account])
        let binding = try self.binding(.commandCode)
        let reader = self.reader()
        let first = try await reader.read(binding, expected: nil)
        XCTAssertEqual(first.plan, "GOAT")
        XCTAssertNotNil(first.windows.last?.resetAt)
        QuotaHTTPFixture.reset([
            account,
            QuotaHTTPFixtureResponse(
                status: 500,
                body: Data("synthetic-error".utf8),
                headers: [:],
                finishes: true,
                redirect: nil
            ),
            credits, account,
        ])
        let next = try await reader.read(binding, expected: first.identity)
        XCTAssertNil(next.plan)
        XCTAssertNil(next.windows.last?.resetAt)
        XCTAssertNil(next.windows.last?.usedPercent)
        XCTAssertEqual(next.windows.first?.usedPercent, 20)
        XCTAssertFalse(next.isComplete)
        XCTAssertEqual(QuotaHTTPFixture.requests.count, 4)
    }

    func testSecretsAreRedactedAndCancellationDoesNotDispatch() async throws {
        let binding = try self.binding(.commandCode)
        XCTAssertFalse(String(describing: binding.key).contains("fixture-key"))
        XCTAssertFalse(String(reflecting: binding).contains("fixture-key"))
        QuotaHTTPFixture.reset([])
        let reader = self.reader()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await reader.read(binding, expected: nil)
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled read dispatched")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertTrue(QuotaHTTPFixture.requests.isEmpty)
    }

    func testNoSuccessfulQuotaSourcePreservesTypedFailureAfterFinalProof() async throws {
        let account = try self.commandAccount("synthetic-org")
        for (status, expected) in [
            (500, QuotaFailure.offline), (404, .unsupported), (200, .invalidResponse),
        ] {
            let failed = QuotaHTTPFixtureResponse(
                status: status,
                body: Data("{\"unrelated\":true}".utf8),
                headers: [:],
                finishes: true,
                redirect: nil
            )
            QuotaHTTPFixture.reset([account, failed, failed, account])
            do {
                _ = try await self.reader().read(self.binding(.commandCode), expected: nil)
                XCTFail("No verified quota result was accepted")
            } catch { XCTAssertEqual(error as? QuotaFailure, expected) }
            XCTAssertEqual(QuotaHTTPFixture.requests.count, 4)
            QuotaHTTPFixture.reset([account, failed, failed, try self.commandAccount("other-org")])
            do {
                _ = try await self.reader().read(self.binding(.commandCode), expected: nil)
                XCTFail("Final identity switch was accepted")
            } catch { XCTAssertEqual(error as? QuotaFailure, .authenticationRequired) }
        }
    }

    func testMissingPlanOrFutureCycleCannotTurnFailedCreditsIntoSuccess() async throws {
        let account = try self.commandAccount("synthetic-org")
        let failed = QuotaHTTPFixtureResponse(
            status: 500,
            body: Data(),
            headers: [:],
            finishes: true,
            redirect: nil
        )
        for plan: [String: Any] in [
            ["status": "active"],
            [
                "planId": "individual-goat", "status": "active",
                "currentPeriodStart": "2028-01-01T00:00:00Z",
            ],
        ] {
            QuotaHTTPFixture.reset([account, try self.response(["data": plan]), failed, account])
            do {
                _ = try await self.reader().read(self.binding(.commandCode), expected: nil)
                XCTFail("Unverified plan converted failure to success")
            } catch { XCTAssertEqual(error as? QuotaFailure, .offline) }
            XCTAssertEqual(QuotaHTTPFixture.requests.count, 4)
        }
    }

    private func reader() -> QuotaAPIReader {
        let instant = self.now
        return QuotaAPIReader(
            policy: .standard,
            maximumWindows: QuotaRefreshPolicy.standard.maximumWindows,
            now: { instant },
            configuration: {
                let configuration = URLSessionConfiguration.ephemeral
                configuration.protocolClasses = [QuotaHTTPFixture.self]
                return configuration
            }
        )
    }

    private func binding(_ kind: QuotaAPIKind) throws -> QuotaAPIBinding {
        try QuotaAPIBinding(kind: kind, key: QuotaAPIKey(id: UUID(), value: "fixture-key"))
    }

    private func commandAccount(_ organization: String) throws -> QuotaHTTPFixtureResponse {
        try self.response([
            "success": true, "user": ["id": "synthetic-user"], "org": ["id": organization],
        ])
    }

    private func subscription() -> QuotaHTTPFixtureResponse {
        QuotaHTTPFixtureResponse(
            status: 200,
            body: Data(
                """
                {"data":{"planId":"individual-goat","status":"active",
                "currentPeriodEnd":"2027-02-01T00:00:00Z"}}
                """.utf8
            ),
            headers: [:],
            finishes: true,
            redirect: nil
        )
    }

    private func response(_ object: [String: Any]) throws -> QuotaHTTPFixtureResponse {
        try QuotaHTTPFixtureResponse(
            status: 200,
            body: JSONSerialization.data(withJSONObject: object),
            headers: [:],
            finishes: true,
            redirect: nil
        )
    }
}
