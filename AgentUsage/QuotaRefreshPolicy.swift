import Foundation

struct QuotaRefreshPolicy: Sendable {
    private static let defaultRefreshSeconds = 60
    private static let defaultTimeoutSeconds = 15
    private static let defaultRetrySeconds = 30
    private static let defaultMaximumWindows = 64
    static let standard = Self(
        refreshInterval: .seconds(Self.defaultRefreshSeconds),
        timeout: .seconds(Self.defaultTimeoutSeconds),
        retryDelay: .seconds(Self.defaultRetrySeconds),
        presentationInterval: .seconds(1),
        maximumWindows: Self.defaultMaximumWindows
    )

    let refreshInterval: Duration
    let timeout: Duration
    let retryDelay: Duration
    let presentationInterval: Duration
    let maximumWindows: Int

    var isValid: Bool {
        self.refreshInterval > .zero && self.timeout > .zero && self.retryDelay > .zero
            && self.presentationInterval > .zero && self.maximumWindows > 0
    }

    var refreshSeconds: TimeInterval { self.refreshInterval / .seconds(1) }
    var retrySeconds: TimeInterval { self.retryDelay / .seconds(1) }

    @MainActor
    func presentationTask(
        sleep: @escaping @Sendable (Duration) async throws -> Void,
        tick: @escaping @MainActor () -> Void
    ) -> Task<Void, Never> {
        let interval = self.presentationInterval
        return Task {
            while !Task.isCancelled {
                do { try await sleep(interval) } catch { return }
                if !Task.isCancelled { tick() }
            }
        }
    }
}
