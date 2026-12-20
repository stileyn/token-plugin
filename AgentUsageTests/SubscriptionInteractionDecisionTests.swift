import XCTest

@MainActor
final class SubscriptionInteractionDecisionTests: XCTestCase {
    private let visibleIDs = ["a", "b", "c"]

    func testLayoutMoveUsesLiveDestinationIdentityAndRejectsVanishedTargets() {
        let token = "api:command-code:00000000-0000-0000-0000-000000000001"
        var layout = QuotaSubscriptionLayout(
            record: .init(order: ["client:codex", "client:opencode-go", token], hidden: [])
        )
        XCTAssertFalse(layout.moveVisible(token, .destination(.before("missing"))))
        XCTAssertTrue(layout.remove("client:codex"))
        XCTAssertFalse(layout.moveVisible(token, .destination(.before("client:codex"))))
        XCTAssertFalse(layout.moveVisible(token, .destination(.after("client:codex"))))
        XCTAssertEqual(layout.order, ["client:opencode-go", token])
        XCTAssertTrue(layout.moveVisible(token, .destination(.before("client:opencode-go"))))
        XCTAssertEqual(layout.order, [token, "client:opencode-go"])
    }

    func testSettingsRoutingSeparatesOrdinaryAndSubscriptionWindows() {
        XCTAssertEqual(
            SettingsRouting.plan(action: .settings, hasWindow: false),
            SettingsWindowPlan(resetNavigation: true, routeSubscriptions: false)
        )
        XCTAssertEqual(
            SettingsRouting.plan(action: .settings, hasWindow: true),
            SettingsWindowPlan(resetNavigation: false, routeSubscriptions: false)
        )
        for hasWindow in [false, true] {
            XCTAssertEqual(
                SettingsRouting.plan(action: .subscriptions, hasWindow: hasWindow),
                SettingsWindowPlan(resetNavigation: false, routeSubscriptions: true)
            )
        }
        XCTAssertEqual(
            SettingsRouting.scrollAnchor(for: .subscriptions, hasSubscriptions: true),
            "settings-subscriptions-anchor"
        )
        XCTAssertNil(
            SettingsRouting.scrollAnchor(for: .subscriptions, hasSubscriptions: false)
        )
    }

    func testSettingsNavigationDirectRouteAndReset() {
        let navigation = SettingsNavigation()
        XCTAssertNil(navigation.request)
        navigation.startOrdinaryWindow()
        XCTAssertNil(navigation.request)
        let first = navigation.openSubscriptions()
        XCTAssertEqual(first.destination, .subscriptions)
        XCTAssertEqual(first.token, 1)
        XCTAssertEqual(navigation.request, first)
        let second = navigation.openSubscriptions()
        XCTAssertEqual(second.token, 2)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(navigation.request, second)
        navigation.closeWindow()
        XCTAssertNil(navigation.request)
        navigation.startOrdinaryWindow()
        XCTAssertNil(navigation.request)
    }

    func testFocusHandoffAndFeedbackForAdjacentMoves() {
        XCTAssertEqual(
            SubscriptionLayoutInteraction.move(
                token: "b",
                name: "Beta",
                offset: -1,
                visibleIDs: self.visibleIDs
            ),
            SubscriptionLayoutFeedback(
                focus: .block("b"),
                announcement: "Beta moved to position 1 of 3."
            )
        )
        XCTAssertNil(
            SubscriptionLayoutInteraction.move(
                token: "a",
                name: "Alpha",
                offset: -1,
                visibleIDs: self.visibleIDs
            )
        )
        XCTAssertNil(
            SubscriptionLayoutInteraction.move(
                token: "c",
                name: "Gamma",
                offset: 1,
                visibleIDs: self.visibleIDs
            )
        )
    }

    func testFocusHandoffAndFeedbackForDropMoveAndNoOp() {
        XCTAssertEqual(
            SubscriptionLayoutInteraction.move(
                token: "c",
                name: "Gamma",
                destination: .before("a"),
                visibleIDs: self.visibleIDs
            ),
            SubscriptionLayoutFeedback(
                focus: .block("c"),
                announcement: "Gamma moved to position 1 of 3."
            )
        )
        XCTAssertNil(
            SubscriptionLayoutInteraction.move(
                token: "b",
                name: "Beta",
                destination: .before("c"),
                visibleIDs: self.visibleIDs
            )
        )
        XCTAssertNil(
            SubscriptionLayoutInteraction.move(
                token: "b",
                name: "Beta",
                destination: .before("missing"),
                visibleIDs: self.visibleIDs
            )
        )
    }

    func testFocusHandoffAndFeedbackForHideNeighborAndLastBlock() {
        XCTAssertEqual(
            SubscriptionLayoutInteraction.hide(
                token: "b",
                name: "Beta",
                visibleIDs: self.visibleIDs
            ),
            SubscriptionLayoutFeedback(
                focus: .block("c"),
                announcement: "Beta hidden. 2 of 3 subscriptions shown."
            )
        )
        XCTAssertEqual(
            SubscriptionLayoutInteraction.hide(
                token: "c",
                name: "Gamma",
                visibleIDs: self.visibleIDs
            ),
            SubscriptionLayoutFeedback(
                focus: .block("b"),
                announcement: "Gamma hidden. 2 of 3 subscriptions shown."
            )
        )
        XCTAssertEqual(
            SubscriptionLayoutInteraction.hide(
                token: "a",
                name: "Alpha",
                visibleIDs: ["a"]
            ),
            SubscriptionLayoutFeedback(
                focus: .manageSubscriptions,
                announcement:
                    "Alpha hidden. All subscriptions hidden. Manage subscriptions is available."
            )
        )
        XCTAssertNil(
            SubscriptionLayoutInteraction.hide(
                token: "missing",
                name: "Missing",
                visibleIDs: self.visibleIDs
            )
        )
    }

    func testFocusHandoffAndFeedbackForShowConnectedAndRequired() {
        XCTAssertEqual(
            SubscriptionLayoutInteraction.show(
                token: "c",
                name: "Gamma",
                isConnected: true
            ),
            SubscriptionLayoutFeedback(
                focus: .settingsEntry("c"),
                announcement: "Gamma shown in panel."
            )
        )
        XCTAssertEqual(
            SubscriptionLayoutInteraction.show(
                token: "c",
                name: "Gamma",
                isConnected: false
            ),
            SubscriptionLayoutFeedback(
                focus: .settingsEntry("c"),
                announcement: "Gamma shown in panel. Connection required."
            )
        )
    }
}
