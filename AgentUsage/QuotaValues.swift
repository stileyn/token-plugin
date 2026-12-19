import Foundation

enum QuotaValues {
    enum PercentageUnit {
        case fraction
        case percent
    }

    enum EpochUnit {
        case seconds
        case milliseconds
    }

    private static let millisecondsPerSecond = 1_000.0

    static func percent(_ value: Double?, unit: PercentageUnit) throws -> Int? {
        guard let value else {
            return nil
        }
        let percent = unit == .fraction ? value * 100 : value
        guard percent.isFinite, (0...100).contains(percent) else {
            throw QuotaFailure.invalidResponse
        }
        return Int(percent.rounded())
    }

    static func instant(_ value: Double, unit: EpochUnit) throws -> Date {
        let seconds = unit == .milliseconds ? value / self.millisecondsPerSecond : value
        let date = Date(timeIntervalSince1970: seconds)
        guard seconds.isFinite, date >= .distantPast, date <= .distantFuture else {
            throw QuotaFailure.invalidResponse
        }
        return date
    }
}
