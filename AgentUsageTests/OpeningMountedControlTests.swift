import SwiftUI
import XCTest

private let kMountedInitialTokens = 1_200
private let kMountedWidth: CGFloat = 100
private let kMountedHeight: CGFloat = 50

@MainActor
private final class OpeningCountModel: ObservableObject {
    @Published var tokens: Int? = kMountedInitialTokens
    var renderedTokens: Int?
    var rendered = false
}

private struct OpeningMountedButton: View {
    @ObservedObject var model: OpeningCountModel

    var body: some View {
        PeriodButton(
            period: .today,
            value: TokenFormatter.compact(self.model.tokens ?? kMountedInitialTokens),
            accessibilityValue: "Synthetic tokens",
            totalTokens: self.model.tokens,
            isSelected: false,
            reportsOpeningTarget: true,
            identifierPrefix: "mounted"
        ) { XCTFail("Unexpected selection") }
        .frame(width: kMountedWidth, height: kMountedHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: self.model.tokens, initial: true) {
            self.model.renderedTokens = self.model.tokens
            self.model.rendered = true
        }
    }
}

@MainActor
final class OpeningMountedControlTests: XCTestCase {
    private func render(_ tokens: Int?, model: OpeningCountModel, host: NSView) async throws {
        model.rendered = false
        model.tokens = tokens
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            if model.rendered, model.renderedTokens == tokens {
                return
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("Mounted PeriodButton did not render \(String(describing: tokens))")
        throw CocoaError(.coderInvalidValue)
    }

    func testMountedExactCountObserverRemovalRecoveryAndReopen() async throws {
        let model = OpeningCountModel()
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        let fixture = OpeningFixture(screenHeight: 1_440, host: host)
        defer { fixture.cleanup() }
        host.rootView = AnyView(
            OpeningMountedButton(model: model).environment(\.openingProbe, fixture.probe)
        )
        fixture.present()
        try await self.render(1_200, model: model, host: host)
        fixture.begin(1_200)
        _ = try await fixture.report(samples: 1, failure: nil)

        try await self.render(1_201, model: model, host: host)
        XCTAssertEqual(TokenFormatter.compact(1_200), TokenFormatter.compact(1_201))
        fixture.begin(1_201)
        let changed = try await fixture.report(samples: 2, failure: nil)
        XCTAssertEqual(changed.samples.last?.totalTokens, 1_201)

        try await self.render(nil, model: model, host: host)
        fixture.begin(1_201)
        _ = try await fixture.report(samples: 2, failure: "target-removed")

        try await self.render(1_201, model: model, host: host)
        fixture.begin(1_201)
        _ = try await fixture.report(samples: 3, failure: nil)
        fixture.probe.dismissed()
        fixture.present()
        fixture.begin(1_201)
        let reopened = try await fixture.report(samples: 4, failure: nil)
        XCTAssertEqual(Set(reopened.samples.map(\.activationAt)).count, 4)
        XCTAssertEqual(fixture.reads, 4)
    }
}
