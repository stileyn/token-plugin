import Foundation

extension QuotaCoordinator {
    var orderedConnections: [QuotaConnectionState] {
        self.connections.values.sorted { first, second in
            (first.connection.name, first.id.uuidString) < (
                second.connection.name, second.id.uuidString
            )
        }
    }

    var providers: [ProviderUsage] {
        let instant = self.currentDate
        return self.orderedConnections.filter(\.isVisible).map { state in
            let windows =
                state.isEnabled
                ? state.windows.map { window in
                    window.presentation(now: instant, calendar: .current, locale: .current)
                }
                : []
            let updated = state.lastSuccessfulCheck.map { date in
                "Last successful check \(date.formatted(date: .abbreviated, time: .shortened))"
            }
            let availability =
                state.status == .ready && windows.isEmpty ? "Limits unavailable" : state.statusText
            let status = [availability, updated].compactMap(\.self).joined(separator: " · ")
            return ProviderUsage(
                id: state.id.uuidString,
                name: state.connection.name,
                plan: state.plan,
                status: status,
                checksEnabled: state.isEnabled && state.canEnable,
                windows: windows
            )
        }
    }
}
