import Foundation
import XCTest

final class LocalDiscoveryLocationsTests: XCTestCase {
    func testStandardLocationsAreDerivedFromInjectedRootsInStableOrder() throws {
        let fixture = try CodexHistoryFixture()
        let home = fixture.root.appendingPathComponent("synthetic-home")
        let support = fixture.root.appendingPathComponent("synthetic-support")
        let locations = LocalDiscoveryLocations(home: home, applicationSupport: support)
        XCTAssertEqual(locations.fixed.map(\.source), [.openCode, .codex, .kimiCode, .codex])
        let expected = [
            home.appendingPathComponent(".local/share/opencode/opencode.db"),
            home.appendingPathComponent(".codex"),
            home.appendingPathComponent(".kimi-code"),
            support.appendingPathComponent("orca/codex-runtime-home/home"),
        ]
        XCTAssertEqual(locations.fixed.map(\.url), expected)
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: support.path))
    }

    func testManagedProfilesUseInstalledOrcaLayoutWithoutReadingRegistryFiles() throws {
        let fixture = try CodexHistoryFixture()
        let root = fixture.root
        let locations = LocalDiscoveryLocations(home: root, applicationSupport: root)
        let collections = locations.collections
        let codex = try XCTUnwrap(collections.first { $0.source == .codex })
        let openCode = try XCTUnwrap(collections.first { $0.source == .openCode })
        let codexProfile = codex.root.appendingPathComponent("synthetic-profile")
        let openProfile = openCode.root.appendingPathComponent("synthetic-profile")
        XCTAssertEqual(
            codex.location(for: codexProfile).url,
            fixture.root.appendingPathComponent("orca/codex-accounts/synthetic-profile/home")
        )
        XCTAssertEqual(
            openCode.location(for: openProfile).url,
            fixture.root.appendingPathComponent(
                "orca/managed-data-accounts/opencode/synthetic-profile/data/opencode/opencode.db"
            )
        )
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: fixture.root.path), [])
    }
}
