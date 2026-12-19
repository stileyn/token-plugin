import Foundation
import XCTest

final class KimiWireFileTests: XCTestCase {
    private let metadata = """
        {"type":"metadata","protocol_version":"1.5","created_at":1797674400000,
        "min_protocol_version":"1.5"}
        """

    private func consume(_ lines: [String], agent: String = "main") -> KimiWireFile {
        let file = KimiWireFile(agent: agent)
        for line in lines { file.consume(Data(line.utf8)) }
        file.finish()
        return file
    }

    private func usage(_ fields: String = "", scope: String = "turn") -> String {
        """
        {"type":"usage.record","agentId":"main","model":"alias","time":1797674400000,
        "usageScope":"\(scope)","usage":{"inputOther":60,"output":20,
        "inputCacheRead":30,"inputCacheCreation":10\(fields)}}
        """
    }

    func testDurableCallsIncludeCompactionAndIndependentEqualValues() {
        let file = self.consume([
            self.metadata, self.usage(), self.usage(), self.usage(scope: "session"),
            "{\"type\":\"agent.status_updated\",\"usage\":{\"total\":99999}}",
            "{\"type\":\"context.append_message\",\"message\":{\"usage\":99999}}",
        ])
        XCTAssertTrue(file.issues.isEmpty)
        XCTAssertEqual(file.events.map(\.ordinal), [1, 2, 3])
        XCTAssertEqual(file.events.map(\.tokens.total), [120, 120, 120])
        XCTAssertEqual(file.events.map(\.scope), ["turn", "turn", "session"])
    }

    func testUsageOrdinalIgnoresStreamingAndUnrelatedPhysicalLines() {
        let first = self.consume([self.metadata, self.usage()])
        let second = self.consume([
            self.metadata, "{\"type\":\"chunk\"}", "{\"type\":\"chunk\"}", self.usage(),
        ])
        XCTAssertEqual(first.events, second.events)
    }

    func testEstimatedPartialAndMissingUsageStayGapsWithoutCredit() {
        let empty = """
            {"type":"usage.record","agentId":"main","model":"alias","time":1797674400000,
            "usage":{"inputOther":0,"output":0,"inputCacheCreation":0}}
            """
        let file = self.consume([
            self.metadata, self.usage(",\"source\":\"estimated\""),
            self.usage(",\"source\":\"partial\""), empty, self.usage(),
        ])
        XCTAssertEqual(file.events.count, 1)
        XCTAssertEqual(file.events.first?.ordinal, 4)
        XCTAssertTrue(file.issues.contains("Kimi usage not reported"))
        XCTAssertTrue(file.issues.contains("Kimi estimated or partial usage excluded"))
    }

    func testUnknownVersionAndMissingMetadataGetCompatibilityWarning() {
        for header in [
            "{\"type\":\"metadata\",\"protocol_version\":\"2.0\",\"created_at\":1797674400000}",
            """
            {"type":"metadata","protocol_version":"1.5","created_at":1797674400000,
            "min_protocol_version":"2.0"}
            """,
            "{\"type\":\"chunk\"}",
        ] {
            let file = self.consume([header, self.usage()])
            XCTAssertTrue(file.events.isEmpty)
            XCTAssertTrue(file.issues.contains("Kimi unsupported wire format"))
        }
    }

    func testMalformedCounterTypesAndOverflowDoNotHideValidPeers() {
        let valid = self.usage()
        for (counter, value) in [
            ("inputOther", 60), ("output", 20), ("inputCacheRead", 30), ("inputCacheCreation", 10),
        ] {
            for invalid in ["true", "false", "-1", "1.5", "9223372036854775807"] {
                let line = valid.replacingOccurrences(
                    of: "\"\(counter)\":\(value)", with: "\"\(counter)\":\(invalid)"
                )
                let file = self.consume([self.metadata, line, valid])
                XCTAssertEqual(file.events.count, 1)
                XCTAssertFalse(file.issues.isEmpty)
            }
        }
    }

    func testLastForkMarkerBoundsInheritedUsageWithoutDroppingSuffix() {
        let marker = "{\"type\":\"forked\",\"agentId\":\"main\",\"time\":1797674400001}"
        let file = self.consume([
            self.metadata, self.usage(), marker, self.usage(), marker, self.usage(),
        ])
        XCTAssertEqual(file.inheritedCount, 2)
        XCTAssertEqual(file.events.map(\.ordinal), [1, 2, 3])
    }
    func testInvalidMarkerCannotEstablishInheritedBoundary() {
        for marker in [
            "{\"type\":\"forked\",\"agentId\":\"child\",\"time\":1797674400001}",
            "{\"type\":\"forked\",\"time\":1797674400001}",
        ] {
            let file = self.consume([self.metadata, self.usage(), marker, self.usage()])
            XCTAssertNil(file.inheritedCount)
            XCTAssertTrue(file.hasInvalidMarker)
            XCTAssertTrue(file.issues.contains("Kimi invalid fork provenance"))
        }
    }

    func testUnsupportedConcatenatedSuffixKeepsOnlyVerifiedPrefix() {
        let unknown =
            "{\"type\":\"metadata\",\"protocol_version\":\"2.0\",\"created_at\":1797674400000}"
        let file = self.consume([self.metadata, self.usage(), unknown, self.usage()])
        XCTAssertEqual(file.events.count, 1)
        XCTAssertTrue(file.issues.contains("Kimi unsupported wire format"))
    }
    func testMissingMalformedTimestampAndEmptyWireCannotClaimCompleteCoverage() {
        let empty = self.consume([])
        XCTAssertTrue(empty.events.isEmpty)
        XCTAssertFalse(empty.issues.isEmpty)
        for field in [
            "", ",\"created_at\":true", ",\"created_at\":0", ",\"created_at\":\"invalid\"",
        ] {
            let header = "{\"type\":\"metadata\",\"protocol_version\":\"1.5\"\(field)}"
            let file = self.consume([header, self.usage()])
            XCTAssertTrue(file.events.isEmpty)
            XCTAssertFalse(file.issues.isEmpty)
        }
        let valid = self.consume([self.metadata])
        XCTAssertTrue(valid.events.isEmpty)
        XCTAssertTrue(valid.issues.isEmpty)
    }
}
