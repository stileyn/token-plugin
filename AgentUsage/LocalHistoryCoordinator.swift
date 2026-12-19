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
    static let setupMessage =
        "Choose an OpenCode database, Codex home or Kimi Code home in Settings"
    @Published private(set) var snapshot: DashboardSnapshot
    @Published private var sources: [LocalHistorySource: LocalSourceSelection]
    @Published private(set) var isRefreshing = false
    @Published private(set) var status: String
    @Published private(set) var sourceSummaries: [LocalHistorySource: LocalSourceSummary] = [:]
    private let preferences: LocalSourcePreferences
    private let reader: LocalHistoryReader
    private let context: @MainActor () -> (calendar: Calendar, now: Date)
    private var operation = UUID()
    private var task: Task<Void, Never>?
    private var cached: LocalHistorySnapshot?

    var hasEnabledSource: Bool {
        self.sources.values.contains(where: \.isEnabled)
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
        self.context = { (calendar(), now()) }
        var choices: [LocalHistorySource: LocalSourceSelection] = [:]
        for kind in LocalHistorySource.allCases { choices[kind] = preferences.load(source: kind) }
        self.sources = choices
        let enabled = choices.values.contains(where: \.isEnabled)
        let reason =
            choices.isEmpty
            ? Self.setupMessage : enabled ? "Loading local history…" : "Local history is disabled"
        self.status = reason
        self.snapshot = LocalDashboardPresentation.unavailable(reason, loading: enabled)
    }

    func selectedSource(_ kind: LocalHistorySource) -> LocalSourceSelection? {
        self.sources[kind]
    }

    func selectionFailed() {
        self.status = "Could not select the local source. Try again."
    }

    @discardableResult
    func choose(_ url: URL, kind: LocalHistorySource) -> Task<Void, Never>? {
        self.prepare(kind: kind, preserving: false) {
            try await self.reader.selection(for: url, source: kind)
        }
    }

    @discardableResult
    func use(
        _ candidate: LocalDiscoveryCandidate, discovery: LocalSourceDiscovery
    ) -> Task<Void, Never>? {
        guard !self.isRefreshing else {
            return nil
        }
        return self.prepare(kind: candidate.source, preserving: true) {
            try await self.reader.prepare(candidate, discovery: discovery)
        }
    }

    func discoveryApprovals() async throws -> (
        locations: [LocalDiscoveryLocation], issues: Set<LocalDiscoveryIssue>
    ) {
        try await self.reader.discoveryApprovals(self.sources)
    }

    private func prepare(
        kind: LocalHistorySource,
        preserving: Bool,
        selection: @escaping @MainActor () async throws -> LocalSourceSelection
    ) -> Task<Void, Never>? {
        let token = self.begin(clear: !preserving)
        if !preserving {
            self.sourceSummaries.removeValue(forKey: kind)
            guard self.persist(nil, kind: kind) else {
                return nil
            }
            self.status = "Opening the selected \(kind.rawValue) source…"
            self.snapshot = LocalDashboardPresentation.unavailable(self.status, loading: true)
        }
        self.isRefreshing = true
        self.task = Task {
            do {
                let selected = try await selection()
                guard self.operation == token, !Task.isCancelled else {
                    return
                }
                guard self.persist(selected, kind: kind) else {
                    return
                }
                self.cached = nil
                self.sourceSummaries.removeValue(forKey: kind)
                self.status = "Loading local history…"
                self.snapshot = LocalDashboardPresentation.unavailable(self.status, loading: true)
                await self.load(token: token)
            } catch {
                guard self.operation == token, !Task.isCancelled else {
                    return
                }
                if preserving {
                    self.finish()
                    self.status = (error as? LocalDiscoveryIssue ?? .unavailable).rawValue
                } else {
                    let gap = "\(kind.rawValue) selection unavailable"
                    await self.load(token: token, additionalGap: gap)
                }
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
        self.task = Task { await self.load(token: token) }
        return self.task
    }

    @discardableResult
    func calendarChanged() -> Task<Void, Never>? {
        guard !self.isRefreshing, let cached, self.hasEnabledSource else {
            return nil
        }
        let token = self.begin(clear: false)
        self.isRefreshing = true
        self.task = Task { await self.load(token: token, cached: cached) }
        return self.task
    }

    private func reloadAfterChange() -> Task<Void, Never>? {
        let loading = self.hasEnabledSource
        self.status = loading ? "Loading local history…" : "Local history is disabled"
        if self.sources.isEmpty {
            self.status = Self.setupMessage
        }
        self.snapshot = LocalDashboardPresentation.unavailable(self.status, loading: loading)
        return loading ? self.refresh() : nil
    }

    private func load(
        token: UUID, additionalGap: String? = nil, cached: LocalHistorySnapshot? = nil
    ) async {
        guard self.operation == token, !Task.isCancelled else {
            return
        }
        do {
            let batch = try await self.reader.readSources(
                self.sources, additionalGap: additionalGap, cached: cached
            )
            guard self.operation == token, !Task.isCancelled else {
                return
            }
            for (kind, selected) in batch.selections {
                guard self.persist(selected, kind: kind) else {
                    return
                }
            }
            for kind in batch.failed { self.sourceSummaries[kind]?.isStale = true }
            guard cached != nil || !batch.sources.isEmpty else {
                self.fail(token, reason: batch.history.issues.sorted().joined(separator: ", "))
                return
            }
            let periods = try await LocalHistoryPeriods.project(
                batch.history, sources: batch.sources, reader: self.reader, current: self.context
            )
            let summaries = periods.sourceSummaries
            guard self.operation == token else {
                return
            }
            for kind in batch.sources.keys where summaries[kind] == nil {
                self.sourceSummaries[kind]?.isStale = true
            }
            self.sourceSummaries.merge(summaries) { _, fresh in fresh }
            self.cached = batch.history
            self.snapshot = LocalDashboardPresentation.snapshot(periods)
            self.finish()
        } catch {
            guard self.operation == token, !Task.isCancelled else {
                return
            }
            self.fail(token, reason: Self.unavailableMessage)
        }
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
            self.sources[kind] = selection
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
