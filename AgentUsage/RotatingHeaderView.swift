import SwiftUI

private enum RotationMetrics {
    static let height = 44.0
    static let spacing = 2.0
    static let phraseLineLimit = 2
}

struct RotatingHeaderView: View {
    let phrases: [HeaderPhrase]
    let isRefreshing: Bool
    let onRefresh: () -> Void

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @State private var model = HeaderRotation()
    @State private var rotation: Task<Void, Never>?

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: RotationMetrics.spacing) {
                Text("Agents")
                    .font(.headline)
                self.summary
            }
            Spacer()
            if self.isRefreshing {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Refreshing usage")
                    .accessibilityIdentifier("refresh-pending")
                    .dashboardLayoutFrame("header-refresh-pending")
            }
            Button(action: self.onRefresh) {
                Label("Refresh usage", systemImage: "arrow.clockwise")
                    .labelStyle(.iconOnly)
            }
            .accessibilityLabel("Refresh usage")
            .accessibilityIdentifier("refresh-usage")
            .dashboardLayoutFrame("header-refresh-button")
        }
        .frame(height: RotationMetrics.height, alignment: .topLeading)
        .onAppear {
            self.model.updatePhrases(self.phrases)
            self.startRotation()
        }
        .onDisappear(perform: self.stopRotation)
        .onChange(of: self.phrases) {
            self.model.updatePhrases(self.phrases)
            if self.model.canRotate {
                self.startRotation()
            } else {
                self.stopRotation()
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(
                self.model.phrases.isEmpty
                    ? self.phrases.first?.text ?? PeriodDataStatus.unavailable.fallbackText
                    : self.model.currentPhrase
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(RotationMetrics.phraseLineLimit)
            .opacity(self.model.opacity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Agents activity summary")
        .accessibilityValue(self.phrases.map(\.text).joined(separator: ", "))
        .accessibilityIdentifier("agents-activity-summary")
        .focusable()
    }

    private func startRotation() {
        guard self.rotation == nil, self.model.canRotate else {
            return
        }
        self.rotation = Task { @MainActor in
            let clock = ContinuousClock()
            let startedAt = clock.now
            var schedule = RotationSchedule()
            while !Task.isCancelled {
                do {
                    try await clock.sleep(until: startedAt + schedule.takeNextStart())
                } catch {
                    return
                }
                await self.transition()
            }
        }
    }

    private func transition() async {
        guard self.model.canRotate, self.model.phase == .idle else {
            return
        }
        if self.reduceMotion {
            self.model.startTransition(reduceMotion: true)
            return
        }
        withAnimation(.easeInOut(duration: RotationTiming.fadeOut)) {
            self.model.startTransition(reduceMotion: false)
        }
        try? await Task.sleep(for: .seconds(RotationTiming.fadeOut))
        guard !Task.isCancelled else {
            return
        }
        withAnimation(.easeInOut(duration: RotationTiming.fadeIn)) {
            self.model.swap()
        }
        try? await Task.sleep(for: .seconds(RotationTiming.fadeIn))
        self.model.finishTransition()
    }

    private func stopRotation() {
        self.rotation?.cancel()
        self.rotation = nil
        self.model.cancel()
    }
}
