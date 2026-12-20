import Foundation

struct QuotaProcessPolicy: Sendable {
    private static let defaultMaximumExecutableBytes = 536_870_912
    private static let defaultMaximumOutputBytes = 1_048_576
    private static let defaultMaximumFrameBytes = 262_144
    private static let defaultMaximumFrames = 128
    private static let defaultReadBytes = 8_192
    private static let defaultReadinessMilliseconds: Int32 = 25
    private static let defaultGraceMilliseconds = 250
    static let standard = Self(
        maximumExecutableBytes: Self.defaultMaximumExecutableBytes,
        maximumOutputBytes: Self.defaultMaximumOutputBytes,
        maximumFrameBytes: Self.defaultMaximumFrameBytes,
        maximumFrames: Self.defaultMaximumFrames,
        readBytes: Self.defaultReadBytes,
        readinessMilliseconds: Self.defaultReadinessMilliseconds,
        terminationGrace: .milliseconds(Self.defaultGraceMilliseconds)
    )

    let maximumExecutableBytes: Int
    let maximumOutputBytes: Int
    let maximumFrameBytes: Int
    let maximumFrames: Int
    let readBytes: Int
    let readinessMilliseconds: Int32
    let terminationGrace: Duration

    var isValid: Bool {
        self.maximumExecutableBytes > 0 && self.maximumOutputBytes > 0
            && self.maximumFrameBytes > 0 && self.maximumFrameBytes <= self.maximumOutputBytes
            && self.maximumFrames > 0 && self.readBytes > 0
            && self.readinessMilliseconds > 0 && self.terminationGrace > .zero
    }
}
