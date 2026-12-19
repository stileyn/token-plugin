import Foundation
import Testing

@MainActor
final class LocalHistoryTestContext {
    let name = "LocalHistoryTests.\(UUID().uuidString)"
    let defaults: UserDefaults
    var now: Date
    var calendar: Calendar

    init() throws {
        self.defaults = try #require(UserDefaults(suiteName: self.name))
        self.now = try LocalUsageFixtures.date("2026-12-16T12:00:00Z")
        self.calendar = try LocalUsageFixtures.calendar()
    }

    func coordinator(reader: LocalHistoryReader) -> LocalHistoryCoordinator {
        LocalHistoryCoordinator(
            preferences: LocalSourcePreferences(defaults: self.defaults),
            reader: reader,
            now: { self.now },
            calendar: { self.calendar }
        )
    }

    func clean() {
        self.defaults.removePersistentDomain(forName: self.name)
    }

    func settle(_ history: LocalHistoryCoordinator) async throws {
        while history.isRefreshing {
            try await Task.sleep(for: .milliseconds(1))
        }
    }
}
