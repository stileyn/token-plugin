struct CodexTokenCounters: Decodable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case input = "input_tokens"
        case cachedInput = "cached_input_tokens"
        case cacheWrite = "cache_write_input_tokens"
        case output = "output_tokens"
        case reasoningOutput = "reasoning_output_tokens"
        case total = "total_tokens"
    }

    let input: Int64
    let cachedInput: Int64
    let cacheWrite: Int64
    let output: Int64
    let reasoningOutput: Int64
    let total: Int64

    var fingerprint: String { self.components.map(String.init).joined(separator: ":") }

    private var components: [Int64] {
        [
            self.input, self.cachedInput, self.cacheWrite, self.output, self.reasoningOutput,
            self.total,
        ]
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.input = try container.decode(Int64.self, forKey: .input)
        self.cachedInput = try container.decode(Int64.self, forKey: .cachedInput)
        self.cacheWrite =
            try container.contains(.cacheWrite)
            ? container.decode(Int64.self, forKey: .cacheWrite) : 0
        self.output = try container.decode(Int64.self, forKey: .output)
        self.reasoningOutput = try container.decode(Int64.self, forKey: .reasoningOutput)
        self.total = try container.decode(Int64.self, forKey: .total)
        guard self.total >= 0 else { throw LocalUsageError.invalidCounter }
        _ = try self.normalized()
    }

    func progresses(from previous: Self?, by last: Self) -> Bool {
        let baseline = previous?.components ?? Array(repeating: 0, count: self.components.count)
        return zip(zip(self.components, baseline), last.components).allSatisfy { pair, increment in
            pair.0 >= pair.1 && pair.0 - pair.1 == increment
        }
    }

    func prefixCeiling(excluding usage: Self) -> [Int64] {
        let pairs = zip(self.components, usage.components)
        guard pairs.allSatisfy({ $0 >= $1 }) else {
            return []
        }
        return pairs.map { $0 - $1 }
    }

    func fits(below ceiling: [Int64]) -> Bool {
        zip(self.components, ceiling).allSatisfy { $0 <= $1 }
    }

    func normalized() throws -> LocalTokenUsage {
        try RecordedTokenCounters(
            input: self.input,
            output: self.output,
            reasoning: self.reasoningOutput,
            cacheRead: self.cachedInput,
            cacheWrite: self.cacheWrite
        ).normalized(using: .inclusiveInputAndOutput)
    }
}
