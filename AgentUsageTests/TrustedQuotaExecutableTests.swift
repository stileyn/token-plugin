import Darwin
import Foundation
import XCTest

final class TrustedQuotaExecutableTests: XCTestCase {
    func testPrivilegeBitsAreRejectedWithoutExecutingOrChangingFiles() {
        let ordinary = mode_t(0o755)
        XCTAssertTrue(TrustedQuotaExecutable.permitsMode(ordinary))
        XCTAssertFalse(TrustedQuotaExecutable.permitsMode(ordinary | S_ISUID))
        XCTAssertFalse(TrustedQuotaExecutable.permitsMode(ordinary | S_ISGID))
        XCTAssertFalse(TrustedQuotaExecutable.permitsMode(ordinary | S_ISUID | S_ISGID))
    }

    func testSignedNativeSelectionPinsIdentityAndImageBound() throws {
        let fixture = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let size = try XCTUnwrap(
            fixture.executable.resourceValues(forKeys: [.fileSizeKey]).fileSize
        )
        let selected = try TrustedQuotaExecutable.select(fixture.executable, maximumBytes: size)
        XCTAssertEqual(
            selected.url,
            fixture.executable.resolvingSymlinksInPath().standardizedFileURL
        )
        XCTAssertNoThrow(try selected.revalidate(maximumBytes: size))
        XCTAssertThrowsError(
            try TrustedQuotaExecutable.select(fixture.executable, maximumBytes: size - 1)
        )
    }

    func testReplacementAndLossRequireReconnection() throws {
        let fixture = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let selected = try TrustedQuotaExecutable.select(fixture.executable, maximumBytes: Int.max)
        let replacement = fixture.directory.appendingPathComponent("replacement")
        try FileManager.default.copyItem(at: fixture.executable, to: replacement)
        try FileManager.default.removeItem(at: fixture.executable)
        try FileManager.default.moveItem(at: replacement, to: fixture.executable)
        XCTAssertThrowsError(try selected.revalidate(maximumBytes: Int.max)) { error in
            XCTAssertEqual(error as? QuotaFailure, .authenticationRequired)
        }
        let next = try TrustedQuotaExecutable.select(fixture.executable, maximumBytes: Int.max)
        try FileManager.default.removeItem(at: fixture.executable)
        XCTAssertThrowsError(try next.revalidate(maximumBytes: Int.max)) { error in
            XCTAssertEqual(error as? QuotaFailure, .authenticationRequired)
        }
    }

    func testScriptsAndAlteredCodeAreRejectedWithoutExecution() throws {
        let fixture = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let original = try Data(contentsOf: fixture.executable)
        try Data("#! synthetic non-native input\n".utf8).write(to: fixture.executable)
        XCTAssertThrowsError(
            try TrustedQuotaExecutable.select(fixture.executable, maximumBytes: Int.max)
        )
        var changed = original
        changed[changed.startIndex] = 0
        try changed.write(to: fixture.executable)
        XCTAssertThrowsError(
            try TrustedQuotaExecutable.select(fixture.executable, maximumBytes: Int.max)
        )
        var alteredImage = original
        alteredImage[alteredImage.count / 2] ^= 1
        try alteredImage.write(to: fixture.executable)
        XCTAssertThrowsError(
            try TrustedQuotaExecutable.select(fixture.executable, maximumBytes: Int.max)
        ) { error in XCTAssertEqual(error as? QuotaFailure, .authenticationRequired) }
        XCTAssertThrowsError(
            try TrustedQuotaExecutable.select(fixture.directory, maximumBytes: Int.max)
        )
    }

    func testSelectedSymlinkCannotRedirectThePinnedClient() throws {
        let fixture = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let link = fixture.directory.appendingPathComponent("selected-link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: fixture.executable)
        let selected = try TrustedQuotaExecutable.select(link, maximumBytes: Int.max)
        XCTAssertNoThrow(try selected.revalidate(maximumBytes: Int.max))
        let other = fixture.directory.appendingPathComponent("other-client")
        try FileManager.default.copyItem(at: fixture.executable, to: other)
        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other)
        XCTAssertThrowsError(try selected.revalidate(maximumBytes: Int.max))
    }
}
