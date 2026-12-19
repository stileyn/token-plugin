import SwiftUI

struct LocalSourceDiscoveryView: View {
    @ObservedObject var history: LocalHistoryCoordinator
    @State private var discovery = LocalSourceDiscovery()
    @State private var result: LocalDiscoverySnapshot?
    @State private var status =
        "Search checks local source locations only. Usage is read after Add."
    @State private var isFinding = false
    @State private var generation = UUID()
    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Button("Find local sources") { self.find() }
                    .disabled(self.isFinding)
                    .accessibilityIdentifier("find-local-sources")
                if self.isFinding {
                    Button("Cancel") { self.cancel() }
                        .accessibilityIdentifier("cancel-local-discovery")
                }
            }
            Text(self.status)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let result = self.result {
                ForEach(result.candidates) { candidate in
                    self.candidateRow(candidate)
                }
            }
        }
        .onDisappear { self.cancel() }
    }

    private func candidateRow(_ candidate: LocalDiscoveryCandidate) -> some View {
        VStack(alignment: .leading) {
            let labels = Set(candidate.aliases.map(\.label)).sorted().joined(separator: ", ")
            Text(labels)
                .fontWeight(.medium)
            Text(candidate.url.path)
                .font(.caption)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Button("Add") {
                self.history.use(candidate, discovery: self.discovery)
            }
            .accessibilityLabel("Add \(labels)")
            .disabled(
                self.isFinding || self.history.isRefreshing
                    || self.history.blockedSources[candidate.source] != nil
            )
            .accessibilityIdentifier(
                "use-local-source-\(candidate.id.device)-\(candidate.id.inode)"
            )
        }
    }

    private func find() {
        self.generation = UUID()
        let token = self.generation
        self.isFinding = true
        self.status = "Finding local sources…"
        self.task = Task { await self.search(token: token) }
    }

    private func search(token: UUID) async {
        do {
            let manager = FileManager.default
            guard
                let support = manager.urls(
                    for: .applicationSupportDirectory,
                    in: .userDomainMask
                ).first
            else { throw LocalDiscoveryIssue.unavailable }
            let roots = LocalDiscoveryLocations(
                home: manager.homeDirectoryForCurrentUser,
                applicationSupport: support
            )
            let approved = try await self.history.locations()
            let locations = approved.locations.map { key, url in
                LocalDiscoveryLocation(source: key.kind, label: "Current choice", url: url)
            }
            let found = try await self.discovery.find(
                in: roots,
                approved: locations,
                limits: .standard
            )
            guard self.generation == token, !Task.isCancelled else {
                return
            }
            let issues = found.issues.union(approved.issues)
            self.result = found
            self.status =
                issues.isEmpty
                ? (found.candidates.isEmpty
                    ? "No local sources found. Choose a location manually."
                    : "Choose a source to enable reading.")
                : issues.map(\.rawValue).sorted().joined(separator: " ")
        } catch {
            guard self.generation == token, !Task.isCancelled else {
                return
            }
            self.status =
                error as? CodexReadError == .limitExceeded
                ? LocalDiscoveryIssue.limit.rawValue
                : (error as? LocalDiscoveryIssue ?? .unavailable).rawValue
        }
        self.isFinding = false
        self.task = nil
    }

    private func cancel() {
        self.generation = UUID()
        self.task?.cancel()
        self.task = nil
        if self.isFinding { self.status = "Search cancelled. Existing choices were kept." }
        self.isFinding = false
    }
}
