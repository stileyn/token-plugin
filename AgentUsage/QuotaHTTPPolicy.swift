import Foundation

struct QuotaHTTPPolicy: Sendable {
    private static let success = 200
    private static let unauthorized = 401
    private static let forbidden = 403
    private static let notFound = 404
    private static let tooManyRequests = 429
    private static let serverErrors = 500...599
    private static let defaultMaximumBytes = 1_048_576
    static let standard = Self(
        timeout: QuotaRefreshPolicy.standard.timeout,
        maximumBytes: Self.defaultMaximumBytes,
        retryDelay: QuotaRefreshPolicy.standard.retryDelay
    )

    let timeout: Duration
    let maximumBytes: Int
    let retryDelay: Duration

    var isValid: Bool { self.timeout > .zero && self.maximumBytes > 0 && self.retryDelay > .zero }

    func failure(status: Int, retryAfter: String?, now: Date) -> QuotaFailure? {
        switch status {
        case Self.success:
            nil

        case Self.unauthorized, Self.forbidden:
            .authenticationRequired

        case Self.notFound:
            .unsupported

        case Self.tooManyRequests:
            .rateLimited(retryAt: self.retryDate(retryAfter, now: now))

        case Self.serverErrors:
            .offline

        default:
            .invalidResponse
        }
    }

    private func retryDate(_ value: String?, now: Date) -> Date {
        let fallback = now.addingTimeInterval(self.retryDelay / .seconds(1))
        guard let value else {
            return fallback
        }
        if let seconds = Double(value), seconds.isFinite, seconds >= 0 {
            let date = now.addingTimeInterval(seconds)
            return date <= .distantFuture ? max(fallback, date) : fallback
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.isLenient = false
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.date(from: value).map { max(fallback, $0) } ?? fallback
    }
}
