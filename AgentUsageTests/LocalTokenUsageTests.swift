import Foundation
import Testing

struct LocalTokenUsageTests {
    @Test
    func inclusiveAndSeparateExamplesBothContributeOneHundredTwenty() throws {
        let inclusive = RecordedTokenCounters(
            input: 100, output: 20, reasoning: 5, cacheRead: 60, cacheWrite: 10
        )
        let separate = RecordedTokenCounters(
            input: 30, output: 15, reasoning: 5, cacheRead: 60, cacheWrite: 10
        )
        let codex = try inclusive.normalized(using: .inclusiveInputAndOutput)
        let openCode = try separate.normalized(using: .separateComponents)
        #expect(codex == openCode)
        #expect(openCode.total == 120)
    }

    @Test
    func invalidAndOverlappingCountersFailWithoutWrapping() {
        let negative = RecordedTokenCounters(
            input: -1, output: 0, reasoning: 0, cacheRead: 0, cacheWrite: 0
        )
        #expect(throws: LocalUsageError.invalidCounter) {
            try negative.normalized(using: .separateComponents)
        }
        let overlap = RecordedTokenCounters(
            input: 10, output: 1, reasoning: 2, cacheRead: 11, cacheWrite: 0
        )
        #expect(throws: LocalUsageError.overlappingCounters) {
            try overlap.normalized(using: .inclusiveInputAndOutput)
        }
        let reasoningOverlap = RecordedTokenCounters(
            input: 100, output: 20, reasoning: 21, cacheRead: 60, cacheWrite: 10
        )
        #expect(throws: LocalUsageError.overlappingCounters) {
            try reasoningOverlap.normalized(using: .inclusiveInputAndOutput)
        }
        let overflow = RecordedTokenCounters(
            input: Int64.max, output: 1, reasoning: 0, cacheRead: 0, cacheWrite: 0
        )
        #expect(throws: LocalUsageError.overflow) {
            try overflow.normalized(using: .separateComponents)
        }
    }

    @Test
    func decoderRejectsFractionsAndOutOfRangeCounters() {
        for input in ["1.5", "9223372036854775808"] {
            let json =
                "{\"input\":\(input),\"output\":0,\"reasoning\":0,\"cacheRead\":0,\"cacheWrite\":0}"
            #expect(throws: DecodingError.self) {
                try JSONDecoder().decode(RecordedTokenCounters.self, from: Data(json.utf8))
            }
        }
    }

    @Test
    func valuesBeyondThirtyTwoBitsRemainExact() throws {
        let usage = try LocalTokenUsage(
            uncachedInput: 4_500_000_000,
            cacheRead: 61_000_000,
            cacheWrite: 234_567,
            generatedOutput: 0
        )
        #expect(usage.total == 4_561_234_567)
    }

    @Test
    func modelStepsCompactionAndSubagentsQualifyButToolResultsDoNot() throws {
        let usage = try LocalTokenUsage(
            uncachedInput: 120, cacheRead: 0, cacheWrite: 0, generatedOutput: 0
        )
        let identity = try LocalResponseIdentity(
            client: .openCode, sessionID: "parent", responseID: "reply"
        )
        let cases: [(LocalEventKind, Bool)] = [
            (.assistant, true), (.compaction, true), (.toolResult, false), (.other, false),
        ]
        for (kind, expected) in cases {
            let record = LocalUsageRecord(
                identity: identity,
                timestamp: nil,
                kind: kind,
                providerID: "commandcode",
                modelID: "model-a",
                tokens: usage
            )
            #expect(record.countsAsRequest == expected)
        }
        let subagent = try LocalResponseIdentity(
            client: .openCode, sessionID: "child", responseID: "reply"
        )
        #expect(identity != subagent)
        #expect(throws: LocalUsageError.missingIdentity) {
            try LocalResponseIdentity(client: .openCode, sessionID: "", responseID: "reply")
        }
        let zero = try LocalTokenUsage(
            uncachedInput: 0, cacheRead: 0, cacheWrite: 0, generatedOutput: 0
        )
        let failed = LocalUsageRecord(
            identity: identity,
            timestamp: nil,
            kind: .assistant,
            providerID: nil,
            modelID: nil,
            tokens: zero
        )
        #expect(!failed.countsAsRequest)
    }
}
