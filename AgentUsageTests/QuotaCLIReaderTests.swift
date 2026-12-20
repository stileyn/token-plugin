import Foundation
import XCTest

@MainActor
final class QuotaCLIReaderTests: XCTestCase {
    func testCodexSetupAndRefreshUseVerifiedIdentityAndOnlyAllowedRPC() async throws {
        let fixture = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let reader = QuotaCLITestContext.reader()
        let prepared = try await reader.prepare(fixture.executable, kind: .codex)
        XCTAssertEqual(prepared.reading.windows.map(\.usedPercent), [20, 40])
        XCTAssertEqual(prepared.reading.identity.accountID, "fixture-user")
        let refreshed = try await reader.read(
            try XCTUnwrap(prepared.binding.client),
            expected: prepared.reading.identity
        )
        XCTAssertEqual(refreshed, prepared.reading)
    }

    func testGoReusesLocationAndServiceForAnotherRefresh() async throws {
        let fixture = try QuotaCLITestContext("synthetic-opencode")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let reader = QuotaCLITestContext.reader()
        let prepared: QuotaPrepared
        do { prepared = try await reader.prepare(fixture.executable, kind: .openCode) } catch {
            XCTFail("Go setup failed: \(error)")
            return
        }
        XCTAssertEqual(try XCTUnwrap(prepared.binding.client).serviceID, 900_001)
        XCTAssertEqual(prepared.reading.windows.map(\.id), ["rolling", "weekly", "monthly"])
        let refreshed: QuotaReading
        do {
            refreshed = try await reader.read(
                try XCTUnwrap(prepared.binding.client),
                expected: prepared.reading.identity
            )
        } catch {
            let count = try String(
                contentsOf: try XCTUnwrap(prepared.binding.client).directory.url
                    .appendingPathComponent(
                        "fixture-call-count"
                    ),
                encoding: .utf8
            )
            XCTFail("Go refresh failed after \(count) requests: \(error)")
            return
        }
        XCTAssertEqual(refreshed, prepared.reading)
        let countURL = try XCTUnwrap(prepared.binding.client).directory.url.appendingPathComponent(
            "fixture-call-count"
        )
        XCTAssertEqual(try String(contentsOf: countURL, encoding: .utf8), "10")
    }

    func testGoRefreshRejectsMissingServicePinBeforeAnyCommand() async throws {
        let fixture = try QuotaCLITestContext("synthetic-opencode")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let binding = try QuotaCLIBinding(
            kind: .openCode,
            executable: TrustedQuotaExecutable.select(fixture.executable, maximumBytes: Int.max),
            directory: QuotaClientDirectory(),
            serviceID: nil
        )
        let expected = try QuotaIdentity(
            providerID: "opencode-go",
            accountID: "fixture-credential",
            workspaceID: "fixture-space"
        )
        do {
            _ = try await QuotaCLITestContext.reader().read(binding, expected: expected)
            XCTFail("Unpinned service cannot refresh")
        } catch { XCTAssertEqual(error as? QuotaFailure, .authenticationRequired) }
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: binding.directory.url.appendingPathComponent("fixture-started").path
            )
        )
    }

    func testIdentityAndServiceChangesRejectSetup() async throws {
        for (name, kind, failure) in [
            (
                "synthetic-codex-changed-user", QuotaClientKind.codex,
                QuotaFailure.authenticationRequired
            ),
            ("synthetic-opencode-changed-credential", .openCode, .authenticationRequired),
            ("synthetic-opencode-changed-service", .openCode, .authenticationRequired),
            ("synthetic-opencode-unsupported-service", .openCode, .unsupported),
        ] {
            let fixture = try QuotaCLITestContext(name)
            defer { try? FileManager.default.removeItem(at: fixture.directory) }
            do {
                _ = try await QuotaCLITestContext.reader().prepare(fixture.executable, kind: kind)
                XCTFail("Changed synthetic identity must not connect")
            } catch { XCTAssertEqual(error as? QuotaFailure, failure) }
        }
    }
    func testInitialIdentityGuardPrecedesAnyNewLimitsRequest() async throws {
        let fixture = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let reader = QuotaCLITestContext.reader()
        let prepared = try await reader.prepare(fixture.executable, kind: .codex)
        let root = try XCTUnwrap(prepared.binding.client).directory.url
        try Data().write(to: root.appendingPathComponent("fixture-switched-user"))
        do {
            _ = try await reader.read(
                try XCTUnwrap(prepared.binding.client),
                expected: prepared.reading.identity
            )
            XCTFail("Changed initial user must withdraw")
        } catch { XCTAssertEqual(error as? QuotaFailure, .authenticationRequired) }
        XCTAssertEqual(
            try String(
                contentsOf: root.appendingPathComponent("fixture-limit-calls"),
                encoding: .utf8
            ),
            "1"
        )
        let goFixture = try QuotaCLITestContext("synthetic-opencode-credential-switch")
        defer { try? FileManager.default.removeItem(at: goFixture.directory) }
        let allowance = try await reader.prepare(goFixture.executable, kind: .openCode)
        do {
            _ = try await reader.read(
                try XCTUnwrap(allowance.binding.client),
                expected: allowance.reading.identity
            )
            XCTFail("Changed initial credential must withdraw")
        } catch { XCTAssertEqual(error as? QuotaFailure, .authenticationRequired) }
        XCTAssertEqual(
            try String(
                contentsOf: try XCTUnwrap(allowance.binding.client).directory.url
                    .appendingPathComponent(
                        "fixture-call-count"
                    ),
                encoding: .utf8
            ),
            "7"
        )
    }

    func testChangedGoWorkspaceCannotHideBehindMalformedCounters() async throws {
        for (name, failure) in [
            ("synthetic-opencode-workspace-switch-bad-meter", QuotaFailure.authenticationRequired),
            ("synthetic-opencode-bad-meter", .invalidResponse),
        ] {
            let fixture = try QuotaCLITestContext(name)
            defer { try? FileManager.default.removeItem(at: fixture.directory) }
            let reader = QuotaCLITestContext.reader()
            let prepared = try await reader.prepare(fixture.executable, kind: .openCode)
            do {
                _ = try await reader.read(
                    try XCTUnwrap(prepared.binding.client),
                    expected: prepared.reading.identity
                )
                XCTFail("Malformed refresh must not publish")
            } catch { XCTAssertEqual(error as? QuotaFailure, failure) }
        }
    }

    func testRPCRequiresMatchingNumericIDAndNoReplyMethod() async throws {
        for mode in ["boolean-id", "wrong-id", "reply-method"] {
            let fixture = try QuotaCLITestContext("synthetic-codex-" + mode)
            defer { try? FileManager.default.removeItem(at: fixture.directory) }
            do {
                _ = try await QuotaCLITestContext.reader().prepare(fixture.executable, kind: .codex)
                XCTFail("Malformed RPC reply must not connect")
            } catch { XCTAssertEqual(error as? QuotaFailure, .invalidResponse) }
        }
    }
}
