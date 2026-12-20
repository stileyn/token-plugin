import Foundation
import XCTest

@MainActor
final class QuotaCLIProcessTests: XCTestCase {
    func testMalformedNonzeroAndBoundedOutputCannotPublish() async throws {
        for name in [
            "synthetic-codex-malformed", "synthetic-codex-nonzero", "synthetic-codex-flood",
            "synthetic-codex-stderr-flood",
        ] {
            let fixture = try QuotaCLITestContext(name)
            defer { try? FileManager.default.removeItem(at: fixture.directory) }
            do {
                _ = try await QuotaCLITestContext.reader().prepare(fixture.executable, kind: .codex)
                XCTFail("Invalid synthetic process must not publish")
            } catch { XCTAssertEqual(error as? QuotaFailure, .invalidResponse) }
        }
    }

    func testTimeoutKillsAndReapsOnlyOwnedNoncooperativeChild() async throws {
        let fixture = try QuotaCLITestContext("synthetic-codex-stall")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let binding = try QuotaCLITestContext.binding(fixture.executable)
        let start = ContinuousClock.now
        do {
            _ = try await QuotaCLITestContext.reader().read(
                binding,
                expected: QuotaCLITestContext.identity()
            )
            XCTFail("Stalled synthetic process must time out")
        } catch { XCTAssertEqual(error as? QuotaFailure, .timedOut) }
        XCTAssertLessThan(start.duration(to: .now), QuotaCLITestContext.timeout + .seconds(2))
        try QuotaCLITestContext.assertChildEnded(binding.directory.url)
    }

    func testGoCancellationDrainsOwnedChildAndDoesNotLaunchAnotherCommand() async throws {
        let fixture = try QuotaCLITestContext("synthetic-opencode-stall")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let binding = try QuotaCLIBinding(
            kind: .openCode,
            executable: TrustedQuotaExecutable.select(fixture.executable, maximumBytes: Int.max),
            directory: QuotaClientDirectory(),
            serviceID: 900_001
        )
        let reader = QuotaCLITestContext.reader()
        let identity = try QuotaIdentity(
            providerID: "opencode-go",
            accountID: "fixture-credential",
            workspaceID: "fixture-space"
        )
        let operation = Task { try await reader.read(binding, expected: identity) }
        defer { operation.cancel() }
        let marker = binding.directory.url.appendingPathComponent("fixture-started")
        let deadline = ContinuousClock.now.advanced(by: QuotaCLITestContext.timeout)
        while !FileManager.default.fileExists(atPath: marker.path), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        operation.cancel()
        do {
            _ = try await operation.value
            XCTFail("Cancelled synthetic read must not publish")
        } catch { XCTAssertTrue(error is CancellationError) }
        try QuotaCLITestContext.assertChildEnded(binding.directory.url)
        XCTAssertEqual(
            try String(
                contentsOf: binding.directory.url.appendingPathComponent("fixture-launch-count"),
                encoding: .utf8
            ),
            "1"
        )
    }
}
