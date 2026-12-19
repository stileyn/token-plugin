import Foundation

struct LocalSourceSummary: Sendable {
    let lastSuccessfulAt: Date
    let tokens: Int64
    let isLowerBound: Bool
    var isStale: Bool
}

@MainActor
final class LocalHistoryCoordinator: ObservableObject {
    private static let unavailableMessage =
        "Local history unavailable. Check the selected sources or Refresh."
    static let setupMessage = "Choose an OpenCode database or Codex home in Settings"
    @Published private(set) var snapshot: DashboardSnapshot
    @Published private(set) var source: LocalSourceSelection?
    @Published private(set) var codexSource: LocalSourceSelection?
    @Published private(set) var isRefreshing = false
    @Published private(set) var status: String
    @Published private(set) var sourceSummaries: [LocalHistorySource: LocalSourceSummary] = [:]
    private let preferences: LocalSourcePreferences
    private let reader: LocalHistoryReader
    private let now: () -> Date
    private let calendar: () -> Calendar
    private var operation = UUID()
    private var task: Task<Void, Never>?
    private var cached: LocalHistorySnapshot?

    var hasEnabledSource: Bool {
        LocalHistorySource.allCases.contains { self.selectedSource($0)?.isEnabled == true }
    }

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
        let selected = preferences.load(source: .openCode)
        let codex = preferences.load(source: .codex)
        self.source = selected
        self.codexSource = codex
        let enabled = selected?.isEnabled == true || codex?.isEnabled == true
        let reason =
            selected == nil && codex == nil
            ? Self.setupMessage : enabled ? "Loading local history…" : "Local history is disabled"
        self.status = reason
        self.snapshot = LocalDashboardPresentation.unavailable(reason, loading: enabled)
    }

    func selectedSource(_ kind: LocalHistorySource) -> LocalSourceSelection? {
        kind == .codex ? self.codexSource : self.source
    }

    func selectionFailed() {
        self.status = "Could not select the local source. Try again."
    }

    @discardableResult
    func choose(_ url: URL, kind: LocalHistorySource) -> Task<Void, Never>? {
        let token = self.begin(clear: true)
        self.sourceSummaries.removeValue(forKey: kind)
        guard self.persist(nil, kind: kind) else {
            return nil
        }
        self.status = "Opening the selected \(kind.rawValue) source…"
        self.snapshot = LocalDashboardPresentation.unavailable(self.status, loading: true)
        self.isRefreshing = true
        self.task = Task {
            do {
                let selected = try await self.reader.selection(for: url, source: kind)
                guard self.operation == token, self.persist(selected, kind: kind) else {
                    return
                }
                await self.load(token: token, additionalGap: nil)
            } catch {
                let gap = "\(kind.rawValue) selection unavailable"
                await self.load(token: token, additionalGap: gap)
            }
        }
        return self.task
    }

    @discardableResult
    func setEnabled(_ enabled: Bool, kind: LocalHistorySource) -> Task<Void, Never>? {
        guard let selected = self.selectedSource(kind) else {
            return nil
        }
        _ = self.begin(clear: true)
        self.sourceSummaries.removeValue(forKey: kind)
        guard
            self.persist(
                LocalSourceSelection(bookmark: selected.bookmark, isEnabled: enabled), kind: kind
            )
        else {
            return nil
        }
        return self.reloadAfterChange()
    }

    func remove(kind: LocalHistorySource) {
        _ = self.begin(clear: true)
        self.sourceSummaries.removeValue(forKey: kind)
        guard self.persist(nil, kind: kind) else {
            return
        }
        _ = self.reloadAfterChange()
    }

    @discardableResult
    func refresh() -> Task<Void, Never>? {
        guard !self.isRefreshing, self.hasEnabledSource else {
            return nil
        }
        let token = self.begin(clear: false)
        self.status = "Refreshing local history…"
        self.isRefreshing = true
        self.task = Task { await self.load(token: token, additionalGap: nil) }
        return self.task
    }

    @discardableResult
    func calendarChanged() -> Task<Void, Never>? {
        guard !self.isRefreshing, let cached, self.hasEnabledSource else {
            return nil
        }
        let token = self.begin(clear: false)
        self.isRefreshing = true
        self.task = Task {
            do {
                let periods = try await self.project(cached, sources: [:], token: token)
                guard self.operation == token else {
                    return
                }
                self.snapshot = LocalDashboardPresentation.snapshot(periods)
                self.finish()
            } catch {
                self.fail(token, reason: Self.unavailableMessage)
            }
        }
        return self.task
    }

    private func reloadAfterChange() -> Task<Void, Never>? {
        let loading = self.hasEnabledSource
        self.status = loading ? "Loading local history…" : "Local history is disabled"
        if self.source == nil, self.codexSource == nil { self.status = Self.setupMessage }
        self.snapshot = LocalDashboardPresentation.unavailable(self.status, loading: loading)
        return loading ? self.refresh() : nil
    }

    private func load(token: UUID, additionalGap: String?) async {
        guard self.operation == token, !Task.isCancelled else {
            return
        }
        var gaps = Set(additionalGap.map { [$0] } ?? [])
        var current: [LocalHistorySource: LocalHistorySnapshot] = [:]
        for kind in LocalHistorySource.allCases {
            guard let selected = self.selectedSource(kind), selected.isEnabled else { continue }
            do {
                let result = try await self.reader.read(selected, kind: kind)
                guard self.operation == token, self.persist(result.source, kind: kind) else {
                    return
                }
                current[kind] = result.history
                gaps.formUnion(result.history.issues)
            } catch {
                guard self.operation == token, !Task.isCancelled else {
                    return
                }
                self.sourceSummaries[kind]?.isStale = true
                let reason =
                    error as? CodexReadError == .limitExceeded
                    ? "\(kind.rawValue) read limit reached" : "\(kind.rawValue) history unavailable"
                gaps.insert(reason)
            }
        }
        guard !current.isEmpty else {
            self.fail(token, reason: gaps.sorted().joined(separator: ", "))
            return
        }
        do {
            let records = current.values.flatMap(\.records)
            let history = LocalHistorySnapshot(records: records, issues: gaps)
            let periods = try await self.project(history, sources: current, token: token)
            let summaries = periods.sourceSummaries
            guard self.operation == token else {
                return
            }
            for kind in current.keys where summaries[kind] == nil {
                self.sourceSummaries[kind]?.isStale = true
            }
            self.sourceSummaries.merge(summaries) { _, fresh in fresh }
            self.cached = history
            self.snapshot = LocalDashboardPresentation.snapshot(periods)
            self.finish()
        } catch {
            self.fail(token, reason: Self.unavailableMessage)
        }
    }

    private func project(
        _ history: LocalHistorySnapshot,
        sources: [LocalHistorySource: LocalHistorySnapshot],
        token: UUID
    ) async throws -> LocalHistoryPeriods {
        while self.operation == token, !Task.isCancelled {
            let currentCalendar = self.calendar()
            let currentDate = self.now()
            let periods = try await self.reader.periods(
                from: history,
                sources: sources,
                calendar: currentCalendar,
                now: currentDate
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
        if clear { self.cached = nil }
        return self.operation
    }

    private func persist(_ selection: LocalSourceSelection?, kind: LocalHistorySource) -> Bool {
        do {
            try self.preferences.save(selection, source: kind)
            if kind == .codex { self.codexSource = selection } else { self.source = selection }
            return true
        } catch {
            self.fail(self.operation, reason: Self.unavailableMessage)
            return false
        }
    }

    private func finish() {
        self.isRefreshing = false
        let gaps = self.cached?.issues.sorted() ?? []
        self.status =
            gaps.isEmpty
            ? "Local history is on. Account access is off."
            : gaps.joined(separator: ", ") + ". Account access is off."
        self.task = nil
    }

    private func fail(_ token: UUID, reason: String) {
        guard self.operation == token else {
            return
        }
        self.isRefreshing = false
        self.task = nil
        self.cached = nil
        self.status = reason
        self.snapshot = LocalDashboardPresentation.unavailable(self.status, loading: false)
    }

    deinit {
        self.task?.cancel()
    }
}
