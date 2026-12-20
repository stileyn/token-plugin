import SwiftUI
import XCTest

@MainActor
final class LoginItemSettingsLayoutTests: XCTestCase {
    func testSettingsLayoutCoversLoginStatesWithoutNativeActions() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let history = context.coordinator(
            reader: LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        )
        let model = DashboardModel(history: history, quota: nil)
        let settingsService = LoginItemServiceDouble(status: .notRegistered)
        let settingsHost = NSHostingController(
            rootView: SettingsView(
                model: model,
                navigation: SettingsNavigation(),
                loginItem: LoginItemController(service: settingsService)
            )
        )
        let settingsSize = settingsHost.sizeThatFits(in: CGSize(width: 340, height: 1_000))
        XCTAssertLessThanOrEqual(settingsSize.width, 340)
        XCTAssertGreaterThan(settingsSize.height, 0)
        XCTAssertEqual(settingsService.registerCount, 0)
        XCTAssertEqual(settingsService.unregisterCount, 0)
        XCTAssertEqual(settingsService.openSystemSettingsCount, 0)
        for status in [
            LoginItemServiceStatus.notRegistered,
            .enabled,
            .requiresApproval,
            .notFound,
        ] {
            let service = LoginItemServiceDouble(status: status)
            let controller = LoginItemController(service: service)
            let host = NSHostingController(
                rootView: LoginItemSettingsView(controller: controller)
            )
            for width in [CGFloat(240), PanelLayout.preferredWidth] {
                let size = host.sizeThatFits(in: CGSize(width: width, height: 1_000))
                XCTAssertTrue(size.width.isFinite)
                XCTAssertTrue(size.height.isFinite)
                XCTAssertLessThanOrEqual(size.width, width)
                XCTAssertGreaterThan(size.height, 0)
            }
            XCTAssertEqual(service.registerCount, 0)
            XCTAssertEqual(service.unregisterCount, 0)
            XCTAssertEqual(service.openSystemSettingsCount, 0)
        }
    }
}
