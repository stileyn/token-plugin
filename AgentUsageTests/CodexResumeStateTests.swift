import Foundation
import XCTest

final class CodexResumeStateTests: XCTestCase {
    private func counters(_ multiplier: Int = 1) -> String {
        """
        {"input_tokens":\(100 * multiplier),"cached_input_tokens":\(60 * multiplier),
        "output_tokens":\(20 * multiplier),"reasoning_output_tokens":\(5 * multiplier),
        "total_tokens":\(120 * multiplier)}
        """
    }

    private func legacy(_ total: Int) -> String {
        """
        {"timestamp":"2026-12-19T10:00:00Z","type":"event_msg","payload":{
        "type":"token_count","info":{"total_token_usage":\(self.counters(total)),
        "last_token_usage":\(self.counters())}}}
        """.replacingOccurrences(of: "\n", with: "")
    }

    func testResumedParserPreservesModelProvenanceAndCumulativeProgression() throws {
        let session = try XCTUnwrap(
            String(
                bytes: CodexHistoryFixture.responses("root", replies: [], input: 100).dropLast(),
                encoding: .utf8
            )
        )
        let content = try XCTUnwrap(
            String(
                data: CodexHistoryFixture.responses("root", replies: ["exact"], input: 100),
                encoding: .utf8
            )
        )
        let response = try XCTUnwrap(content.split(separator: "\n").last)
        let prefix = [
            session, "{\"type\":\"turn_context\",\"payload\":{\"model\":\"checkpoint-model\"}}",
            self.legacy(1),
        ]
        let suffix = [self.legacy(1), self.legacy(2), String(response)]
        let first = CodexFileUsage(isArchive: false)
        for line in prefix { first.consume(Data(line.utf8)) }
        let encoded = try JSONEncoder().encode(first.resumeState)
        let resumed = CodexFileUsage(isArchive: false)
        resumed.restore(try JSONDecoder().decode(CodexUsageResumeState.self, from: encoded))
        for line in suffix { resumed.consume(Data(line.utf8)) }
        let complete = CodexFileUsage(isArchive: false)
        for line in prefix + suffix { complete.consume(Data(line.utf8)) }
        XCTAssertEqual(
            (first.observations + resumed.observations).map(\.record),
            complete.observations.map(\.record)
        )
        XCTAssertEqual(resumed.observations.count, 2)
        XCTAssertEqual(resumed.observations.first?.record.modelID, "checkpoint-model")
        XCTAssertEqual(resumed.resumeState, complete.resumeState)
        XCTAssertEqual(resumed.issues, complete.issues)
    }
}
