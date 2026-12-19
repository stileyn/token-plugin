enum PeriodDataStatus: Equatable {
    case complete
    case empty
    case loading
    case partial
    case unavailable

    var fallbackText: String {
        switch self {
        case .complete:
            "Local history"

        case .empty:
            "No local activity"

        case .loading:
            "Loading local history…"

        case .partial:
            "Incomplete local history"

        case .unavailable:
            "Local history unavailable"
        }
    }
}
