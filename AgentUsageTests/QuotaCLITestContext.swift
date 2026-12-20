import Darwin
import Foundation
import XCTest

struct QuotaCLITestContext {
    private static let timeoutSeconds = 2
    private static let fixtureTimestamp: TimeInterval = 1_800_000_000
    private static let maximumOutputBytes = 2_048
    private static let maximumFrameBytes = 1_024
    private static let maximumFrames = 32
    private static let readBytes = 512
    private static let readinessMilliseconds: Int32 = 10
    private static let graceMilliseconds = 100
    static let timeout = Duration.seconds(Self.timeoutSeconds)
    let directory: URL
    let executable: URL

    init(_ name: String) throws {
        let source = Bundle(for: QuotaCLIReaderTests.self).bundleURL.deletingLastPathComponent()
            .appendingPathComponent("QuotaClientFixture")
        let ownedDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        try FileManager.default.createDirectory(
            at: ownedDirectory,
            withIntermediateDirectories: false
        )
        let clientURL = ownedDirectory.appendingPathComponent(name)
        do { try FileManager.default.copyItem(at: source, to: clientURL) } catch {
            try? FileManager.default.removeItem(at: ownedDirectory)
            throw error
        }
        self.directory = ownedDirectory
        self.executable = clientURL
    }
    static func reader() -> QuotaCLIReader {
        let fixedDate = Date(timeIntervalSince1970: Self.fixtureTimestamp)
        let standard = QuotaRefreshPolicy.standard
        return QuotaCLIReader(
            policy: QuotaRefreshPolicy(
                refreshInterval: standard.refreshInterval,
                timeout: Self.timeout,
                retryDelay: standard.retryDelay,
                presentationInterval: standard.presentationInterval,
                maximumWindows: standard.maximumWindows
            ),
            processPolicy: QuotaProcessPolicy(
                maximumExecutableBytes: QuotaProcessPolicy.standard.maximumExecutableBytes,
                maximumOutputBytes: Self.maximumOutputBytes,
                maximumFrameBytes: Self.maximumFrameBytes,
                maximumFrames: Self.maximumFrames,
                readBytes: Self.readBytes,
                readinessMilliseconds: Self.readinessMilliseconds,
                terminationGrace: .milliseconds(Self.graceMilliseconds)
            )
        ) { fixedDate }
    }

    static func identity() throws -> QuotaIdentity {
        try QuotaIdentity(
            providerID: "codex",
            accountID: "fixture-user",
            workspaceID: "fixture-space"
        )
    }

    static func binding(_ url: URL) throws -> QuotaCLIBinding {
        try QuotaCLIBinding(
            kind: .codex,
            executable: TrustedQuotaExecutable.select(url, maximumBytes: Int.max),
            directory: QuotaClientDirectory(),
            serviceID: nil
        )
    }

    static func assertChildEnded(_ directory: URL) throws {
        let marker = directory.appendingPathComponent("fixture-started")
        let text = try String(contentsOf: marker, encoding: .utf8)
        let identifier = try XCTUnwrap(Int32(text))
        XCTAssertEqual(Darwin.kill(identifier, 0), -1)
        XCTAssertEqual(errno, ESRCH)
    }
}
