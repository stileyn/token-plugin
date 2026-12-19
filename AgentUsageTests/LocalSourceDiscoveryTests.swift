import Foundation
import XCTest

final class LocalSourceDiscoveryTests: XCTestCase {
    private func locations(_ fixture: CodexHistoryFixture) -> LocalDiscoveryLocations {
        LocalDiscoveryLocations(
            home: fixture.root.appendingPathComponent("home"),
            applicationSupport: fixture.root.appendingPathComponent("support")
        )
    }

    func testFindsOnlyMetadataWithoutReadingInvalidUsageOrCredentials() async throws {
        let fixture = try CodexHistoryFixture()
        let plan = self.locations(fixture)
        let bytes = Data("not a usage record or SQLite database".utf8)
        let database = try fixture.write(bytes, path: "home/.local/share/opencode/opencode.db")
        _ = try fixture.write(bytes, path: "home/.codex/sessions/a.jsonl")
        let kimiPath = "home/.kimi-code/sessions/work/id/agents/main/wire.jsonl"
        _ = try fixture.write(bytes, path: kimiPath)
        let nativeDiscovery = LocalSourceDiscovery()
        let result = try await nativeDiscovery.find(in: plan, approved: [], limits: .standard)
        XCTAssertEqual(result.candidates.map(\.source), [.openCode, .codex, .kimiCode])
        XCTAssertTrue(result.issues.isEmpty)
        XCTAssertEqual(try Data(contentsOf: database), bytes)
    }

    func testLinkedBothCodexDirectoriesAreOneCandidateWithAliases() async throws {
        let fixture = try CodexHistoryFixture()
        let plan = self.locations(fixture)
        let standard = plan.home.appendingPathComponent(".codex")
        let legacy = plan.applicationSupport.appendingPathComponent("orca/codex-runtime-home/home")
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        for name in ["sessions", "archived_sessions"] {
            let target = standard.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(
                at: legacy.appendingPathComponent(name),
                withDestinationURL: target
            )
        }
        let nativeDiscovery = LocalSourceDiscovery()
        let result = try await nativeDiscovery.find(in: plan, approved: [], limits: .standard)
        XCTAssertEqual(result.candidates.count, 1)
        XCTAssertEqual(result.candidates.first?.url.path, standard.resolvingSymlinksInPath().path)
        XCTAssertEqual(result.candidates.first?.aliases.count, 2)
        XCTAssertTrue(result.issues.isEmpty)
    }

    func testManagedProfilesAndHardLinkedDatabaseAreDeduplicatedByIdentity() async throws {
        let fixture = try CodexHistoryFixture()
        let plan = self.locations(fixture)
        let database = try fixture.write(Data(), path: "home/.local/share/opencode/opencode.db")
        let alias = plan.applicationSupport.appendingPathComponent(
            "orca/managed-data-accounts/opencode/profile/data/opencode/opencode.db"
        )
        try FileManager.default.createDirectory(
            at: alias.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.linkItem(at: database, to: alias)
        let managedPath = "support/orca/codex-accounts/profile/home/sessions/a.jsonl"
        _ = try fixture.write(Data(), path: managedPath)
        _ = try fixture.write(Data(), path: "support/orca/ssh/history-index.json")
        let nativeDiscovery = LocalSourceDiscovery()
        let result = try await nativeDiscovery.find(in: plan, approved: [], limits: .standard)
        XCTAssertEqual(result.candidates.count, 2)
        XCTAssertEqual(result.candidates.first?.source, .openCode)
        XCTAssertEqual(result.candidates.first?.aliases.count, 2)
        XCTAssertTrue(result.issues.isEmpty)
    }

    func testUnrecognizedSymlinkTargetNeedsExplicitApproval() async throws {
        let fixture = try CodexHistoryFixture()
        let plan = self.locations(fixture)
        _ = try fixture.write(Data(), path: "outside/sessions/a.jsonl")
        let target = fixture.root.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: plan.home, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: plan.home.appendingPathComponent(".codex"),
            withDestinationURL: target
        )
        let discovery = LocalSourceDiscovery()
        let refused = try await discovery.find(in: plan, approved: [], limits: .standard)
        XCTAssertTrue(refused.candidates.isEmpty)
        XCTAssertTrue(refused.issues.contains(.outsideRoots))
        let approved = LocalDiscoveryLocation(
            source: .codex,
            label: "Manual choice",
            url: target.resolvingSymlinksInPath()
        )
        let accepted = try await discovery.find(in: plan, approved: [approved], limits: .standard)
        XCTAssertEqual(accepted.candidates.count, 1)
    }

    func testRevalidationRejectsReplacementAtSamePath() async throws {
        let fixture = try CodexHistoryFixture()
        let plan = self.locations(fixture)
        let path = try fixture.write(Data(), path: "home/.local/share/opencode/opencode.db")
        let discovery = LocalSourceDiscovery()
        let result = try await discovery.find(in: plan, approved: [], limits: .standard)
        let candidate = try XCTUnwrap(result.candidates.first)
        try FileManager.default.moveItem(at: path, to: path.appendingPathExtension("old"))
        try Data().write(to: path)
        do {
            _ = try await discovery.revalidate(candidate, limits: .standard)
            XCTFail("Expected changed candidate")
        } catch { XCTAssertEqual(error as? LocalDiscoveryIssue, .changed) }
    }

    func testRemoteAndDeniedLocationsStayExplicitAndKeepLocalPeer() async throws {
        let fixture = try CodexHistoryFixture()
        let plan = self.locations(fixture)
        _ = try fixture.write(Data(), path: "home/.local/share/opencode/opencode.db")
        _ = try fixture.write(Data(), path: "home/.codex/sessions/a.jsonl")
        let remote = plan.home.appendingPathComponent(".codex").resolvingSymlinksInPath()
        let discovery = LocalSourceDiscovery { $0.path != remote.path }
        let result = try await discovery.find(in: plan, approved: [], limits: .standard)
        XCTAssertEqual(result.candidates.count, 1)
        XCTAssertTrue(result.issues.contains(.remote))
        let denied = plan.applicationSupport.appendingPathComponent("orca/codex-accounts")
        try FileManager.default.createDirectory(at: denied, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: denied.path)
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o700],
                ofItemAtPath: denied.path
            )
        }
        let nativeDiscovery = LocalSourceDiscovery()
        let partial = try await nativeDiscovery.find(in: plan, approved: [], limits: .standard)
        XCTAssertEqual(partial.candidates.count, 2)
        XCTAssertTrue(partial.issues.contains(.unavailable))
    }
    func testInvalidProfileKeepsPeerAndDiscoveryBoundsPropagate() async throws {
        let fixture = try CodexHistoryFixture()
        let plan = self.locations(fixture)
        let good = "support/orca/codex-accounts/good/home/sessions/a.jsonl"
        _ = try fixture.write(Data(), path: good)
        let base = plan.applicationSupport.appendingPathComponent("orca/codex-accounts")
        try FileManager.default.createSymbolicLink(
            at: base.appendingPathComponent("bad"),
            withDestinationURL: fixture.root
        )
        let discovery = LocalSourceDiscovery()
        let partial = try await discovery.find(in: plan, approved: [], limits: .standard)
        XCTAssertEqual(partial.candidates.count, 1)
        XCTAssertTrue(partial.issues.contains(.outsideRoots))
        let standard = CodexReadLimits.standard
        let limited = CodexReadLimits(
            timeout: standard.timeout,
            maximumFiles: 1,
            maximumInputBytes: standard.maximumInputBytes,
            maximumExpandedBytes: standard.maximumExpandedBytes,
            maximumRecordBytes: standard.maximumRecordBytes,
            maximumRecords: standard.maximumRecords,
            chunkBytes: standard.chunkBytes,
            maximumWindowLog: standard.maximumWindowLog
        )
        do {
            _ = try await discovery.find(in: plan, approved: [], limits: limited)
            XCTFail("Expected bounded discovery failure")
        } catch { XCTAssertEqual(error as? CodexReadError, .limitExceeded) }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await discovery.find(in: plan, approved: [], limits: .standard)
        }
        do {
            _ = try await task.value
            XCTFail("Expected discovery cancellation")
        } catch { XCTAssertTrue(error is CancellationError) }
    }
    func testRedirectedCollectionAncestorIsRejectedBeforeListingProfiles() async throws {
        let fixture = try CodexHistoryFixture()
        let plan = self.locations(fixture)
        _ = try fixture.write(Data(), path: "outside/codex-accounts/private/home/sessions/a.jsonl")
        try FileManager.default.createDirectory(
            at: plan.applicationSupport,
            withIntermediateDirectories: true
        )
        try FileManager.default.createSymbolicLink(
            at: plan.applicationSupport.appendingPathComponent("orca"),
            withDestinationURL: fixture.root.appendingPathComponent("outside")
        )
        let discovery = LocalSourceDiscovery()
        let result = try await discovery.find(in: plan, approved: [], limits: .standard)
        XCTAssertTrue(result.candidates.isEmpty)
        XCTAssertEqual(result.issues, [.outsideRoots])
    }

    func testBrokenPreviousBookmarkDoesNotAbortOtherApprovals() async throws {
        let fixture = try CodexHistoryFixture()
        let database = try fixture.write(Data(), path: "opencode.db")
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let good = try await reader.prepare(database, kind: .openCode, stores: [])
        let broken = LocalHistoryStore(id: UUID(), bookmark: Data(), isEnabled: true)
        do {
            let lists: [LocalHistorySource: LocalSourceList] = [
                .openCode: try LocalSourceList(stores: [good], isLegacy: false),
                .codex: try LocalSourceList(stores: [broken], isLegacy: false),
            ]
            let approved = try await reader.locations(lists)
            XCTAssertEqual(approved.locations.count, 1)
            XCTAssertEqual(approved.issues, [.unavailable])
        } catch { XCTFail("One invalid bookmark must not abort discovery approvals") }
    }
}
