import Foundation
import UniformTypeIdentifiers
import XCTest

@MainActor
final class SubscriptionDropPayloadTests: XCTestCase {
    func testPayloadMatchesOnlyOneOpaqueMarkerValue() {
        let marker = UUID()
        let payload = SubscriptionDropPayload.data(for: marker)
        XCTAssertEqual(payload.count, 16)
        XCTAssertTrue(SubscriptionDropPayload.matches(payload, marker: marker))
        XCTAssertFalse(SubscriptionDropPayload.matches(nil, marker: marker))
        XCTAssertFalse(SubscriptionDropPayload.matches(payload, marker: nil))
        XCTAssertFalse(SubscriptionDropPayload.matches(Data(), marker: marker))
        XCTAssertFalse(
            SubscriptionDropPayload.matches(Data("client:codex".utf8), marker: marker)
        )
        XCTAssertFalse(
            SubscriptionDropPayload.matches(
                SubscriptionDropPayload.data(for: UUID()),
                marker: marker
            )
        )
    }

    func testProviderUsesNarrowProcessOnlyTypeAndRejectsPlainTextInput() async {
        let marker = UUID()
        let payload = SubscriptionDropPayload.data(for: marker)
        let provider = SubscriptionDropPayload.provider(for: marker)
        XCTAssertEqual(
            provider.registeredTypeIdentifiers,
            [SubscriptionDropPayload.contentType.identifier]
        )
        XCTAssertTrue(
            provider.hasItemConformingToTypeIdentifier(
                SubscriptionDropPayload.contentType.identifier
            )
        )
        XCTAssertFalse(
            provider.hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier)
        )
        let data = await self.loadData(from: provider)
        XCTAssertEqual(data, payload)

        let external = NSItemProvider()
        external.registerDataRepresentation(
            forTypeIdentifier: UTType.utf8PlainText.identifier,
            visibility: .all
        ) { completion in
            completion(Data("client:codex".utf8), nil)
            return nil
        }
        XCTAssertFalse(
            external.hasItemConformingToTypeIdentifier(
                SubscriptionDropPayload.contentType.identifier
            )
        )
        let externalData = await self.loadData(from: external)
        XCTAssertNil(externalData)
    }

    private func loadData(from provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(
                forTypeIdentifier: SubscriptionDropPayload.contentType.identifier
            ) { data, error in
                continuation.resume(returning: error == nil ? data : nil)
            }
        }
    }
}
