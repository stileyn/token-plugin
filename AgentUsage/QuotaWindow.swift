enum QuotaWindowStatus: Equatable {
    case current
    case stale
    case awaitingRefresh
}

struct QuotaWindow: Identifiable, Equatable {
    let id: String
    let name: String
    let usedPercent: Double?
    let resetText: String
    let resetAccessibility: String
    let isBlocked: Bool
    let status: QuotaWindowStatus
    var detail: String?

    var displayName: String {
        self.statusText.map { self.name + " · " + $0 } ?? self.name
    }

    var usedRatio: Double? {
        guard self.status != .awaitingRefresh else {
            return nil
        }
        return self.usedPercent.map { min(max($0 / 100, 0), 1) }
    }

    var usedText: String {
        guard self.status != .awaitingRefresh, let value = self.usedPercent else {
            return "—"
        }
        if value > 0, value < 1 {
            return "<1%"
        }
        if value < 100, value.rounded() == 100 {
            return "<100%"
        }
        if value > 100, value.rounded() == 100 {
            return ">100%"
        }
        return value.formatted(.number.precision(.fractionLength(0))) + "%"
    }

    var meterAccessibilityDescription: String {
        if self.status == .awaitingRefresh {
            return "awaiting refresh, no meter"
        }
        if self.isBlocked {
            return "exhausted, provider blocked"
        }
        if self.usedPercent == 0 {
            return "0% used, empty meter"
        }
        if self.usedPercent == nil {
            return "usage unavailable, no meter"
        }
        return "\(self.usedText) used"
    }

    var statusText: String? {
        guard self.status != .awaitingRefresh else {
            return nil
        }
        if self.isBlocked {
            return self.status == .stale ? "Stale · Exhausted" : "Exhausted"
        }
        return self.status == .stale ? "Stale" : nil
    }

    var accessibilityDescription: String {
        [
            self.name,
            self.meterAccessibilityDescription,
            "reset \(self.resetText)",
            "exact reset \(self.resetAccessibility)",
            self.status == .stale ? "stale reading" : "",
            self.detail ?? "",
        ].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
