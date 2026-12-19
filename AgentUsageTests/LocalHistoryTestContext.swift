import Foundation

enum LocalHistoryTestSetupError: Error {
    case unavailableDefaults
    case timeout
    case unexpectedReadCount
    case missingStore
}

@MainActor
final class LocalHistoryTestContext {
    static let timeoutSeconds: TimeInterval = 60
    let deadline: ContinuousClock.Instant
    let name = "LocalHistoryTests.\(UUID().uuidString)"
    let defaults: UserDefaults
    var now: Date
    var calendar: Calendar

    init() throws {
        self.deadline = ContinuousClock.now.advanced(by: .seconds(Self.timeoutSeconds))
        guard let isolatedDefaults = UserDefaults(suiteName: self.name) else {
            throw LocalHistoryTestSetupError.unavailableDefaults
        }
        self.defaults = isolatedDefaults
        self.now = try LocalUsageFixtures.date("2026-12-16T12:00:00Z")
        self.calendar = try LocalUsageFixtures.calendar()
    }

    func coordinator(reader: LocalHistoryReader) -> LocalHistoryCoordinator {
        LocalHistoryCoordinator(
            preferences: LocalSourcePreferences(defaults: self.defaults),
            reader: reader,
            policy: .standard,
            now: { self.now },
            calendar: { self.calendar }
        )
    }

    func firstKey(
        _ history: LocalHistoryCoordinator,
        kind: LocalHistorySource
    ) throws -> LocalHistoryStoreKey {
        guard let store = history.selectedStores(kind).first else {
            throw LocalHistoryTestSetupError.missingStore
        }
        return LocalHistoryStoreKey(kind: kind, id: store.id)
    }

    func summary(
        _ history: LocalHistoryCoordinator,
        kind: LocalHistorySource
    ) -> LocalSourceSummary? {
        guard let key = try? self.firstKey(history, kind: kind) else {
            return nil
        }
        return history.sourceSummaries[key]
    }

    func removeSources(_ history: LocalHistoryCoordinator, kind: LocalHistorySource) {
        for store in history.selectedStores(kind) {
            history.remove(key: LocalHistoryStoreKey(kind: kind, id: store.id))
        }
    }

    func clean() {
        self.defaults.removePersistentDomain(forName: self.name)
    }

    func settle(_ history: LocalHistoryCoordinator) async throws {
        while history.isRefreshing {
            guard ContinuousClock.now < self.deadline else {
                throw LocalHistoryTestSetupError.timeout
            }
            try await Task.sleep(for: .milliseconds(1))
        }
    }
}
