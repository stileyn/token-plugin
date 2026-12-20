import Foundation
import XCTest

final class OpenCodeGoQuotaProtocolTests: XCTestCase {
    private let directory = URL(fileURLWithPath: "/synthetic-cli-scope")
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testServiceRequiresSupportedVersionAndProcessID() throws {
        let valid = Data("{\"version\":\"2.6.5\",\"pid\":123,\"urls\":[\"discarded\"]}".utf8)
        XCTAssertEqual(try OpenCodeGoQuotaProtocol.service(valid), 123)
        for raw in [
            "{}", "{\"version\":\"2.6.4\",\"pid\":123}", "{\"version\":\"2.6.5\",\"pid\":0}",
        ] {
            XCTAssertThrowsError(try OpenCodeGoQuotaProtocol.service(Data(raw.utf8)))
        }
    }

    func testActiveOAuthLifetimeIsNotChosenByLabelOrLaterConnection() throws {
        let active = try self.connection("credential-one")
        XCTAssertEqual(active.credentialID, "credential-one")
        XCTAssertEqual(active.directory, self.directory.path)
        let stored: [String: Any] = [
            "type": "credential", "id": "credential-one", "method": "oauth",
        ]
        for invalid: [String: Any] in [
            ["type": "env", "name": "fixture-env"],
            ["type": "credential", "id": "fixture", "method": "external"],
            ["type": "credential", "id": "fixture", "method": "oauth", "status": "reauth"],
            ["type": "credential", "id": "fixture", "method": "oauth", "experimental": [:]],
            ["type": "credential", "id": " ", "method": "oauth"],
        ] {
            XCTAssertThrowsError(
                try OpenCodeGoQuotaProtocol.connection(
                    self.integration([invalid, stored]),
                    directory: self.directory
                )
            )
        }
        XCTAssertThrowsError(
            try OpenCodeGoQuotaProtocol.connection(
                self.integration([stored, stored]),
                directory: self.directory
            )
        )
    }

    func testThreeMetersKeepPercentMillisecondsAndExplicitBlock() throws {
        let reading = try self.reading(self.usage(self.allowance(20, blocked: true)))
        XCTAssertEqual(reading.windows.map(\.id), ["rolling", "weekly", "monthly"])
        XCTAssertEqual(reading.windows.map(\.usedPercent), [20, 40, 25])
        XCTAssertEqual(reading.windows.map(\.isBlocked), [true, false, false])
        XCTAssertEqual(reading.windows.first?.resetAt, self.now.addingTimeInterval(300))
        XCTAssertEqual(reading.identity.accountID, "credential-one")
        XCTAssertEqual(reading.identity.workspaceID, "workspace-one")
        XCTAssertEqual(reading.plan, "Go")
        XCTAssertTrue(reading.isComplete)
        let small = try self.reading(self.usage(self.allowance(0.1, blocked: false)))
        XCTAssertEqual(small.windows.first?.usedPercent, 0.1)
    }

    func testAbsentGoDiffersFromSignedOutAndMalformedWindows() throws {
        let noPlan = try self.reading(self.usage([:]))
        XCTAssertTrue(noPlan.windows.isEmpty)
        XCTAssertNil(noPlan.plan)
        let signedOut = try JSONSerialization.data(withJSONObject: [
            "location": ["directory": self.directory.path], "data": NSNull(),
        ])
        XCTAssertThrowsError(try self.reading(signedOut)) { error in
            XCTAssertEqual(error as? QuotaFailure, .authenticationRequired)
        }
        for value in [-1, 101, true, NSNull()] as [Any] {
            let body = try self.usage(self.allowance(value, blocked: false))
            XCTAssertThrowsError(try self.reading(body)) { error in
                XCTAssertEqual(error as? QuotaFailure, .invalidResponse)
            }
        }
        XCTAssertThrowsError(try self.reading(self.usage(["go": NSNull()]))) { error in
            XCTAssertEqual(error as? QuotaFailure, .invalidResponse)
        }
    }

    func testChangedLocationAndWorkspaceCannotKeepOldBinding() throws {
        let body = try self.integration([])
        let altered = try XCTUnwrap(String(data: body, encoding: .utf8))
            .replacingOccurrences(of: self.directory.path, with: "/other-synthetic-scope")
        XCTAssertThrowsError(
            try OpenCodeGoQuotaProtocol.connection(Data(altered.utf8), directory: self.directory)
        )
        let original = try self.reading(self.usage(self.allowance(20, blocked: false)))
        let changedBody = try self.usage(["workspace": ["id": "workspace-two"]])
        let changed = try self.reading(changedBody)
        let connection = QuotaConnection(
            id: UUID(),
            name: "Synthetic Go",
            disclosure: "Synthetic only",
            fallback: "OpenCode usage",
            expectedIdentity: original.identity,
            verifiedIdentity: original.identity,
            clientBinding: nil
        )
        var state = QuotaConnectionState(connection: connection, isEnabled: true)
        XCTAssertThrowsError(
            try state.accept(changed, startedAt: self.now, now: self.now, policy: .standard)
        ) { error in XCTAssertEqual(error as? QuotaFailure, .authenticationRequired) }
    }

    func testWorkspaceChangeCannotBeMaskedByMalformedMeters() throws {
        let connection = try self.connection("credential-one")
        let expected = try self.reading(self.usage(self.allowance(20, blocked: false))).identity
        var changed = self.allowance(true, blocked: false)
        changed["workspace"] = ["id": "workspace-two"]
        XCTAssertThrowsError(
            try OpenCodeGoQuotaProtocol.identity(
                self.usage(changed),
                connection: connection,
                expected: expected
            )
        ) { error in XCTAssertEqual(error as? QuotaFailure, .authenticationRequired) }
        let malformed = try self.usage(self.allowance(true, blocked: false))
        XCTAssertEqual(
            try OpenCodeGoQuotaProtocol.identity(
                malformed,
                connection: connection,
                expected: expected
            ),
            expected
        )
        XCTAssertThrowsError(try self.reading(malformed)) { error in
            XCTAssertEqual(error as? QuotaFailure, .invalidResponse)
        }
    }

    private func integration(_ connections: [[String: Any]]) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "location": ["directory": self.directory.path],
            "data": ["id": "opencode", "connections": connections],
        ])
    }

    private func connection(_ id: String) throws -> OpenCodeGoConnection {
        try OpenCodeGoQuotaProtocol.connection(
            self.integration([
                ["type": "credential", "id": id, "method": "oauth", "label": "not identity"]
            ]),
            directory: self.directory
        )
    }

    private func allowance(_ used: Any, blocked: Bool) -> [String: Any] {
        [
            "go": [
                "rolling": ["percent": used, "limited": blocked, "resetsAt": 1_800_000_300_000],
                "weekly": ["percent": 40, "limited": false, "resetsAt": 1_800_001_000_000],
                "monthly": ["percent": 25, "limited": false, "resetsAt": 1_800_002_000_000],
            ]
        ]
    }

    private func usage(_ extra: [String: Any]) throws -> Data {
        var data: [String: Any] = [
            "workspace": ["id": "workspace-one"],
            "budgets": ["discarded malformed currency data"],
        ]
        data.merge(extra) { _, incoming in incoming }
        return try JSONSerialization.data(withJSONObject: [
            "location": ["directory": self.directory.path], "data": data,
        ])
    }

    private func reading(_ data: Data) throws -> QuotaReading {
        let connection = try self.connection("credential-one")
        return try OpenCodeGoQuotaProtocol.reading(
            data,
            identity: OpenCodeGoQuotaProtocol.identity(data, connection: connection, expected: nil),
            observedAt: self.now,
            maximumWindows: 3
        )
    }
}
