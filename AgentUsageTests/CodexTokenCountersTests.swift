import Foundation
import XCTest

final class CodexTokenCountersTests: XCTestCase {
    private func decode(_ fields: String) throws -> CodexTokenCounters {
        try JSONDecoder().decode(CodexTokenCounters.self, from: Data("{\(fields)}".utf8))
    }

    func testInclusiveCacheAndReasoningContributeExactlyOnce() throws {
        let counters = try self.decode(
            """
            "input_tokens":100,"cached_input_tokens":60,"cache_write_input_tokens":10,
            "output_tokens":20,"reasoning_output_tokens":5,"total_tokens":120
            """
        )
        let expected = try LocalTokenUsage(
            uncachedInput: 30, cacheRead: 60, cacheWrite: 10, generatedOutput: 20
        )
        XCTAssertEqual(try counters.normalized(), expected)
        XCTAssertEqual(counters.total, 120)
    }

    func testLegacyCacheWriteDefaultsToZeroAndLargeCountsStayExact() throws {
        let counters = try self.decode(
            """
            "input_tokens":4500000000,"cached_input_tokens":61000000,
            "output_tokens":20,"reasoning_output_tokens":5,"total_tokens":4500000020
            """
        )
        XCTAssertEqual(counters.cacheWrite, 0)
        XCTAssertEqual(try counters.normalized().total, 4_500_000_020)
    }

    func testEveryCounterRejectsInvalidJSONTypesAndNegativeValues() {
        let keys = [
            "input_tokens", "cached_input_tokens", "cache_write_input_tokens", "output_tokens",
            "reasoning_output_tokens", "total_tokens",
        ]
        for key in keys {
            for value in ["true", "false", "null", "1.5", "9223372036854775808", "-1", "\"1\""] {
                let values = keys.map { "\"\($0)\":\($0 == key ? value : "0")" }
                let fields = values.joined(separator: ",")
                XCTAssertThrowsError(
                    try self.decode(fields),
                    "\(key): \(value)"
                )
            }
        }
    }

    func testOverlappingComponentsAndSumOverflowAreRejected() {
        for fields in [
            """
            "input_tokens":10,"cached_input_tokens":10,"cache_write_input_tokens":1,
            "output_tokens":20,"reasoning_output_tokens":5,"total_tokens":30
            """,
            """
            "input_tokens":10,"cached_input_tokens":0,
            "output_tokens":20,"reasoning_output_tokens":21,"total_tokens":30
            """,
            """
            "input_tokens":9223372036854775807,"cached_input_tokens":0,
            "output_tokens":1,"reasoning_output_tokens":0,"total_tokens":0
            """,
        ] {
            XCTAssertThrowsError(try self.decode(fields))
        }
    }
}
