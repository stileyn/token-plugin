import Foundation

struct QuotaWindowState: Equatable, Sendable {
    private static let maximumDisplayUnits = 2
    let id: String
    let name: String
    let resetRule: String
    let detail: String?
    var usedPercent: Double?
    var isBlocked: Bool
    var resetAt: Date?
    var pendingCutoff: Date?
    var needsCheck = false
    var isStale = false

    init(_ reading: QuotaReadingWindow) {
        self.id = reading.id
        self.name = reading.name
        self.resetRule = reading.resetRule
        self.detail = reading.detail
        self.usedPercent = reading.usedPercent
        self.isBlocked = reading.isBlocked
        self.resetAt = reading.resetAt
    }

    mutating func expire(at now: Date) {
        guard let resetAt, resetAt <= now else {
            return
        }
        self.pendingCutoff = max(self.pendingCutoff ?? resetAt, resetAt)
        self.usedPercent = nil
        self.isBlocked = false
        self.resetAt = nil
        self.needsCheck = true
    }

    func presentation(now: Date, calendar: Calendar, locale: Locale) -> QuotaWindow {
        var current = self
        current.expire(at: now)
        let pending = current.pendingCutoff != nil
        let status: QuotaWindowStatus =
            pending ? .awaitingRefresh : (current.isStale ? .stale : .current)
        let timing =
            pending
            ? (text: "Awaiting refresh", accessible: "Awaiting a new period reading")
            : current.timing(now: now, calendar: calendar, locale: locale)
        return QuotaWindow(
            id: current.id,
            name: current.name,
            usedPercent: current.usedPercent,
            resetText: timing.text,
            resetAccessibility: timing.accessible,
            isBlocked: current.isBlocked,
            status: status,
            detail: pending ? nil : current.detail
        )
    }

    private func timing(
        now: Date,
        calendar: Calendar,
        locale: Locale
    ) -> (text: String, accessible: String) {
        guard let resetAt else {
            return (self.resetRule, "Reset time unavailable. " + self.resetRule)
        }
        var calendar = calendar
        calendar.locale = locale
        let formatter = DateComponentsFormatter()
        formatter.calendar = calendar
        formatter.allowedUnits = [.day, .hour, .minute, .second]
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = Self.maximumDisplayUnits
        let style = Date.FormatStyle(
            date: .abbreviated,
            time: .standard,
            locale: locale,
            calendar: calendar,
            timeZone: calendar.timeZone
        )
        return (
            formatter.string(from: now, to: resetAt) ?? self.resetRule, resetAt.formatted(style)
        )
    }
}
