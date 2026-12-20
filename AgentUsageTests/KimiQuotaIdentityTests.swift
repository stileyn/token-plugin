import Foundation
import XCTest

final class KimiQuotaIdentityTests: XCTestCase {
    func testPersonalIdentityUsesOpaqueUserAndExplicitRegion() throws {
        let personal: [String: Any] = ["type": "personal", "current": true]
        let china = try self.identity([personal], region: .china)
        let international = try self.identity([personal], region: .international)
        XCTAssertEqual(china.providerID, "kimi")
        XCTAssertEqual(china.accountID, "synthetic-user")
        XCTAssertEqual(china.workspaceID, "mainland-cn/personal")
        XCTAssertEqual(international.workspaceID, "global/personal")
        XCTAssertNotEqual(china, international)
        XCTAssertEqual(KimiQuotaRegion.china.host, "api.kimi.com")
        XCTAssertEqual(KimiQuotaRegion.international.host, "api.kimi.ai")
    }

    func testBusinessUsesIDAndRejectsDuplicateOrContradictoryEvidence() throws {
        let business = self.business("synthetic-space", current: true)
        let identity = try self.identity([business], region: .china)
        XCTAssertEqual(identity.workspaceID, "mainland-cn/business/synthetic-space")
        let another = try self.identity(
            [self.business("other-space", current: true)],
            region: .china
        )
        XCTAssertNotEqual(identity, another)
        for entries: [[String: Any]] in [
            [business, business],
            [business, self.business("synthetic-space", current: false)],
            [business, ["type": "personal", "current": true]],
            [
                [
                    "type": "personal", "current": true,
                    "business": ["id": "space", "status": "STATUS_ACTIVE"],
                ]
            ],
            [["type": "personal", "current": true], ["type": "personal", "current": false]],
        ] {
            XCTAssertThrowsError(try self.identity(entries, region: .china)) { error in
                XCTAssertEqual(error as? QuotaFailure, .authenticationRequired)
            }
        }
    }

    func testMissingDisabledAndMalformedIdentityCannotBeInferredFromNames() throws {
        for entries: [[String: Any]] in [
            [],
            [["type": "personal", "current": false]],
            [["type": "personal", "current": 1]],
            [["current": true]],
            [["type": "unknown", "current": true]],
            [self.business(" ", current: true)],
            [
                [
                    "type": "business", "current": true,
                    "business": ["id": "space", "status": "STATUS_DISABLED"],
                ]
            ],
            [["type": "business", "current": true, "business": ["id": "space"]]],
        ] {
            XCTAssertThrowsError(try self.identity(entries, region: .china)) { error in
                XCTAssertEqual(error as? QuotaFailure, .authenticationRequired)
            }
        }
        for raw in [
            "{}", "{\"user_id\":\" \"}", "{\"user_id\":true}", "{\"nickname\":\"synthetic\"}",
        ] {
            XCTAssertThrowsError(
                try KimiQuotaIdentity.decode(
                    user: Data(raw.utf8),
                    workspaces: self.payload([["type": "personal", "current": true]]),
                    region: .china
                )
            )
        }
    }

    private func identity(
        _ entries: [[String: Any]],
        region: KimiQuotaRegion
    ) throws -> QuotaIdentity {
        try KimiQuotaIdentity.decode(
            user: Data(
                "{\"user_id\":\"synthetic-user\",\"email\":\"ignored@example.invalid\"}".utf8
            ),
            workspaces: self.payload(entries),
            region: region
        ).identity
    }

    private func payload(_ entries: [[String: Any]]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["workspaces": entries])
    }

    private func business(_ identifier: String, current: Bool) -> [String: Any] {
        [
            "type": "business", "current": current,
            "business": ["id": identifier, "status": "STATUS_ACTIVE", "name": "Ignored label"],
        ]
    }
}
