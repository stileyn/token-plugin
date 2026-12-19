import Foundation

@MainActor
final class LocalHistoryCoordinator: ObservableObject {
    static let setupMessage = "Choose an OpenCode database in Settings"
    @Published private(set) var snapshot: DashboardSnapshot
    @Published private(set) var source: LocalSourceSelection?
    @Published private(set) var isRefreshing = false
    @Published private(set) var status: String
    private let preferences: LocalSourcePreferences
    private let reader: LocalHistoryReader
    private let now: () -> Date
    private let calendar: () -> Calendar
    private var operation = UUID()
    private var task: Task<Void, Never>?
    private var cached: OpenCodeReadSnapshot?

    convenience init(preferences: LocalSourcePreferences, reader: LocalHistoryReader) {
        self.init(preferences: preferences, reader: reader, now: Date.init) { .current }
    }

    init(
        preferences: LocalSourcePreferences,
        reader: LocalHistoryReader,
        now: @escaping () -> Date,
        calendar: @escaping () -> Calendar
    ) {
        self.preferences = preferences
        self.reader = reader
        self.now = now
        self.calendar = calendar
        let selected = preferences.load()
        self.source = selected
        let enabled = selected?.isEnabled == true
        let reason =
            selected == nil
            ? Self.setupMessage : enabled ? "Loading local history…" : "Local history is disabled"
        self.status = reason
        self.snapshot = LocalDashboardPresentation.unavailable(reason, loading: enabled)
    }

    func selectionFailed() {
        self.status = "Could not select the database. Try again."
    }

    @discardableResult
    func choose(_ url: URL) -> Task<Void, Never>? {
        let token = self.begin(clear: true)
        guard self.persist(nil) else {
            return nil
        }
        self.status = "Opening the selected database…"
        self.snapshot = LocalDashboardPresentation.unavailable(self.status, loading: true)
        self.isRefreshing = true
        self.task = Task {
            do {
                let selected = try await self.reader.selection(for: url)
                guard self.operation == token, self.persist(selected) else {
                    return
                }
                await self.load(selected, token: token)
            } catch {
                self.fail(token)
            }
        }
        return self.task
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) -> Task<Void, Never>? {
        guard let source = self.source else {
            return nil
        }
        _ = self.begin(clear: true)
        guard self.persist(LocalSourceSelection(bookmark: source.bookmark, isEnabled: enabled))
        else {
            return nil
        }
        self.status = enabled ? "Loading local history…" : "Local history is disabled"
        self.snapshot = LocalDashboardPresentation.unavailable(self.status, loading: enabled)
        return enabled ? self.refresh() : nil
    }

    func remove() {
        _ = self.begin(clear: true)
        guard self.persist(nil) else {
            return
        }
        self.status = Self.setupMessage
        self.snapshot = LocalDashboardPresentation.unavailable(self.status, loading: false)
    }

    @discardableResult
    func refresh() -> Task<Void, Never>? {
        guard !self.isRefreshing, let source = self.source, source.isEnabled else {
            return nil
        }
        let token = self.begin(clear: false)
        self.status = "Refreshing local OpenCode history…"
        self.isRefreshing = true
        self.task = Task { await self.load(source, token: token) }
        return self.task
    }

    @discardableResult
    func calendarChanged() -> Task<Void, Never>? {
        guard !self.isRefreshing, let cached, self.source?.isEnabled == true else {
            return nil
        }
        let token = self.begin(clear: false)
        self.isRefreshing = true
        self.task = Task {
            do {
                let periods = try await self.project(cached, token: token)
                guard self.operation == token else {
                    return
                }
                self.snapshot = LocalDashboardPresentation.snapshot(periods)
                self.finish()
            } catch {
                self.fail(token)
            }
        }
        return self.task
    }

    private func load(_ source: LocalSourceSelection, token: UUID) async {
        do {
            let result = try await self.reader.read(source)
            guard self.operation == token else {
                return
            }
            let periods = try await self.project(result.history, token: token)
            guard self.operation == token, self.persist(result.source) else {
                return
            }
            self.cached = result.history
            self.snapshot = LocalDashboardPresentation.snapshot(periods)
            self.finish()
        } catch {
            self.fail(token)
        }
    }

    private func project(
        _ history: OpenCodeReadSnapshot, token: UUID
    ) async throws -> LocalHistoryPeriods {
        while self.operation == token, !Task.isCancelled {
            let currentCalendar = self.calendar()
            let currentDate = self.now()
            let periods = try await self.reader.periods(
                from: history, calendar: currentCalendar, now: currentDate
            )
            let sameDay = currentCalendar.isDate(currentDate, inSameDayAs: self.now())
            if currentCalendar == self.calendar(), sameDay {
                return periods
            }
        }
        throw CancellationError()
    }

    private func begin(clear: Bool) -> UUID {
        self.operation = UUID()
        self.task?.cancel()
        self.task = nil
        self.isRefreshing = false
        if clear {
            self.cached = nil
        }
        return self.operation
    }

    private func persist(_ selection: LocalSourceSelection?) -> Bool {
        do {
            try self.preferences.save(selection)
            self.source = selection
            return true
        } catch {
            self.fail(self.operation)
            return false
        }
    }

    private func finish() {
        self.isRefreshing = false
        self.status = "Local OpenCode history is on. Account access is off."
        self.task = nil
    }

    private func fail(_ token: UUID) {
        guard self.operation == token else {
            return
        }
        self.isRefreshing = false
        self.task = nil
        self.cached = nil
        self.status = "OpenCode history unavailable. Choose the database again or Refresh."
        self.snapshot = LocalDashboardPresentation.unavailable(self.status, loading: false)
    }

    deinit {
        self.task?.cancel()
    }
}
