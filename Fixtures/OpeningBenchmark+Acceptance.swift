enum OpeningBenchmark {
    static let acceptanceLimitNanoseconds: UInt64 = 200_000_000
    static let requiredSamples = 20

    private static let percentileIndex = 18

    static func p95(_ samples: [OpeningSample]) -> UInt64? {
        guard samples.count >= self.requiredSamples else {
            return nil
        }
        return samples.map(\.elapsedNanoseconds).sorted()[Self.percentileIndex]
    }

    static func accepts(_ samples: [OpeningSample]) -> Bool {
        guard let p95 = self.p95(samples) else {
            return false
        }
        return p95 <= self.acceptanceLimitNanoseconds
    }
}
