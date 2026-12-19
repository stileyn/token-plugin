enum LocalUsageError: Error, Equatable {
    case invalidCounter
    case overlappingCounters
    case overflow
    case missingIdentity
}

enum TokenCounterSemantics: Sendable {
    case inclusiveInputAndOutput
    case separateComponents
}

struct RecordedTokenCounters: Decodable, Equatable, Sendable {
    let input: Int64
    let output: Int64
    let reasoning: Int64
    let cacheRead: Int64
    let cacheWrite: Int64

    func normalized(using semantics: TokenCounterSemantics) throws -> LocalTokenUsage {
        let values = [self.input, self.output, self.reasoning, self.cacheRead, self.cacheWrite]
        guard values.allSatisfy({ $0 >= 0 }) else {
            throw LocalUsageError.invalidCounter
        }
        switch semantics {
        case .inclusiveInputAndOutput:
            let cached = try LocalTokenUsage.checkedSum([self.cacheRead, self.cacheWrite])
            guard cached <= self.input, self.reasoning <= self.output else {
                throw LocalUsageError.overlappingCounters
            }
            return try LocalTokenUsage(
                uncachedInput: self.input - cached,
                cacheRead: self.cacheRead,
                cacheWrite: self.cacheWrite,
                generatedOutput: self.output
            )

        case .separateComponents:
            return try LocalTokenUsage(
                uncachedInput: self.input,
                cacheRead: self.cacheRead,
                cacheWrite: self.cacheWrite,
                generatedOutput: LocalTokenUsage.checkedSum([self.output, self.reasoning])
            )
        }
    }
}

struct LocalTokenUsage: Equatable, Sendable {
    let uncachedInput: Int64
    let cacheRead: Int64
    let cacheWrite: Int64
    let generatedOutput: Int64
    let total: Int64

    init(uncachedInput: Int64, cacheRead: Int64, cacheWrite: Int64, generatedOutput: Int64) throws {
        let values = [uncachedInput, cacheRead, cacheWrite, generatedOutput]
        guard values.allSatisfy({ $0 >= 0 }) else {
            throw LocalUsageError.invalidCounter
        }
        self.total = try Self.checkedSum(values)
        self.uncachedInput = uncachedInput
        self.cacheRead = cacheRead
        self.cacheWrite = cacheWrite
        self.generatedOutput = generatedOutput
    }

    static func checkedSum(_ values: [Int64]) throws -> Int64 {
        try values.reduce(0) { total, value in
            let result = total.addingReportingOverflow(value)
            guard !result.overflow else {
                throw LocalUsageError.overflow
            }
            return result.partialValue
        }
    }
}
