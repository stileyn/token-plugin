import Foundation
import XCTest

final class CodexJSONLStreamTests: XCTestCase {
    private func limits(
        input: Int = 1_000_000,
        expanded: Int = 1_000_000,
        record: Int = 1_000,
        window: Int32 = 23
    ) -> CodexReadLimits {
        CodexReadLimits(
            timeout: .seconds(5),
            maximumFiles: 10,
            maximumInputBytes: input,
            maximumExpandedBytes: expanded,
            maximumRecordBytes: record,
            maximumRecords: 100,
            chunkBytes: 8,
            maximumWindowLog: window
        )
    }

    private func read(_ url: URL, compressed: Bool, limits: CodexReadLimits) throws -> [Data] {
        let reader = try CodexJSONLStream(budget: CodexReadBudget(limits: limits))
        var lines: [Data] = []
        try reader.read(url, compressed: compressed) { lines.append($0) }
        return lines
    }

    func testPlainCompressedAndConcatenatedFramesPreserveBoundedLinesWithoutExpansion() throws {
        let fixture = try CodexHistoryFixture()
        let data = Data("{\"a\":1}\n{\"a\":2}\n{\"a\":3}".utf8)
        let plain = try fixture.write(data, path: "plain.jsonl")
        let archive = try fixture.write(data, path: "archive.jsonl.zst", compressed: true)
        let expected = ["{\"a\":1}", "{\"a\":2}", "{\"a\":3}"].map { Data($0.utf8) }
        XCTAssertEqual(try self.read(plain, compressed: false, limits: self.limits()), expected)
        XCTAssertEqual(try self.read(archive, compressed: true, limits: self.limits()), expected)
        let frames =
            try CodexHistoryFixture.compress(Data("first\n".utf8))
            + CodexHistoryFixture.compress(Data("second\n".utf8))
        let multiple = try fixture.write(frames, path: "multi.jsonl.zst")
        XCTAssertEqual(
            try self.read(multiple, compressed: true, limits: self.limits()),
            [Data("first".utf8), Data("second".utf8)]
        )
        let files = try FileManager.default.contentsOfDirectory(atPath: fixture.root.path)
        XCTAssertEqual(files.count, 3)
        XCTAssertEqual(try Data(contentsOf: plain), data)
    }

    func testTruncationGarbageAndAllThreeByteBoundsRejectInput() throws {
        let fixture = try CodexHistoryFixture()
        let data = Data(String(repeating: "a", count: 100).utf8)
        let bytes = try CodexHistoryFixture.compress(data)
        for (index, bad) in [Data(bytes.dropLast()), Data("invalid".utf8), Data()].enumerated() {
            let url = try fixture.write(bad, path: "bad-\(index).zst")
            XCTAssertThrowsError(try self.read(url, compressed: true, limits: self.limits()))
        }
        let archive = try fixture.write(bytes, path: "valid.zst")
        for limits in [self.limits(input: 8), self.limits(expanded: 8), self.limits(record: 8)] {
            XCTAssertThrowsError(try self.read(archive, compressed: true, limits: limits))
        }
        let large = Data(String(repeating: "a", count: 10_000).utf8)
        let wideWindow = try fixture.write(large, path: "wide.zst", compressed: true)
        XCTAssertThrowsError(
            try self.read(wideWindow, compressed: true, limits: self.limits(window: 10))
        ) { error in
            XCTAssertEqual(error as? CodexReadError, .fileLimitExceeded)
        }
    }

    func testMutationDuringReadCannotAppearComplete() throws {
        let fixture = try CodexHistoryFixture()
        let url = try fixture.write(Data("first\n".utf8), path: "changing.jsonl")
        let reader = try CodexJSONLStream(budget: CodexReadBudget(limits: self.limits()))
        var changed = false
        XCTAssertThrowsError(
            try reader.read(url, compressed: false) { _ in
                if !changed {
                    changed = true
                    let writer = try FileHandle(forWritingTo: url)
                    defer { try? writer.close() }
                    try writer.seekToEnd()
                    try writer.write(contentsOf: Data("second\n".utf8))
                }
            }
        )
    }

    func testCancelledReadStopsBeforeOpeningAFile() async throws {
        let fixture = try CodexHistoryFixture()
        let url = try fixture.write(Data("{}\n".utf8), path: "cancel.jsonl")
        let limits = self.limits()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            let reader = try CodexJSONLStream(budget: CodexReadBudget(limits: limits))
            try reader.read(url, compressed: false) { _ in
                XCTFail("Cancelled reader consumed a record")
            }
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled read completed")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }
}
