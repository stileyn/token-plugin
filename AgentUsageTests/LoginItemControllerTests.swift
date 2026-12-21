import Foundation
import XCTest

@MainActor
final class LoginItemServiceDouble: LoginItemService {
    var status: LoginItemServiceStatus
    var registerError: LoginItemServiceFailure?
    var unregisterError: LoginItemServiceFailure?
    var statusAfterRegister: LoginItemServiceStatus?
    var statusAfterUnregister: LoginItemServiceStatus?
    private(set) var registerCount = 0
    private(set) var unregisterCount = 0
    private(set) var openSystemSettingsCount = 0

    init(status: LoginItemServiceStatus) {
        self.status = status
    }

    func register() throws {
        self.registerCount += 1
        if let error = self.registerError {
            throw error
        }
        if let next = self.statusAfterRegister {
            self.status = next
        }
    }

    func unregister() throws {
        self.unregisterCount += 1
        if let error = self.unregisterError {
            throw error
        }
        if let next = self.statusAfterUnregister {
            self.status = next
        }
    }

    func openSystemSettings() {
        self.openSystemSettingsCount += 1
    }
}

@MainActor
final class LoginItemControllerTests: XCTestCase {
    func testInitialStatusReflectsOperatingSystemWithoutMutations() {
        let statuses: [LoginItemServiceStatus] = [
            .notRegistered, .enabled, .requiresApproval, .notFound,
        ]
        let expectedStates: [LoginItemState] = [.off, .enabled, .requiresApproval, .unavailable]
        let expectedOn: [Bool] = [false, true, true, false]
        let expectedReview: [Bool] = [false, false, true, false]
        let expectedTexts = ["Off", "On", "Pending approval", "Unavailable"]
        for index in statuses.indices {
            let service = LoginItemServiceDouble(status: statuses[index])
            let controller = LoginItemController(service: service)
            XCTAssertEqual(controller.state, expectedStates[index])
            XCTAssertEqual(controller.isOn, expectedOn[index])
            XCTAssertEqual(controller.statusText, expectedTexts[index])
            XCTAssertEqual(controller.requiresReview, expectedReview[index])
            XCTAssertNil(controller.message)
            XCTAssertEqual(service.registerCount, 0)
            XCTAssertEqual(service.unregisterCount, 0)
            XCTAssertEqual(service.openSystemSettingsCount, 0)
        }
    }

    func testPendingApprovalAndDeniedShowReviewGuidanceThroughInjectedService() {
        let pendingService = LoginItemServiceDouble(status: .requiresApproval)
        let pending = LoginItemController(service: pendingService)
        XCTAssertTrue(pending.isOn)
        XCTAssertTrue(pending.requiresReview)
        XCTAssertTrue(pending.detailText.contains("System Settings"))
        XCTAssertTrue(pending.detailText.contains("Login Items & Extensions"))
        pending.openSystemSettings()
        XCTAssertEqual(pendingService.openSystemSettingsCount, 1)
        XCTAssertEqual(pendingService.registerCount, 0)
        XCTAssertEqual(pendingService.unregisterCount, 0)

        let deniedService = LoginItemServiceDouble(status: .notRegistered)
        deniedService.registerError = .deniedByUser
        let denied = LoginItemController(service: deniedService)
        denied.setEnabled(true)
        XCTAssertEqual(denied.state, .denied)
        XCTAssertEqual(denied.statusText, "Denied")
        XCTAssertFalse(denied.isOn)
        XCTAssertTrue(denied.requiresReview)
        XCTAssertTrue(denied.detailText.contains("System Settings"))
        XCTAssertEqual(deniedService.registerCount, 1)
        XCTAssertEqual(deniedService.unregisterCount, 0)
        denied.openSystemSettings()
        XCTAssertEqual(deniedService.openSystemSettingsCount, 1)
        deniedService.status = .enabled
        denied.refresh()
        XCTAssertEqual(denied.state, .enabled)
        XCTAssertTrue(denied.isOn)
        XCTAssertFalse(denied.requiresReview)
    }

    func testEnableDisableAndDeclinedRecoveryTransitions() {
        let service = LoginItemServiceDouble(status: .notRegistered)
        service.statusAfterRegister = .requiresApproval
        service.statusAfterUnregister = .notRegistered
        let controller = LoginItemController(service: service)
        controller.setEnabled(true)
        XCTAssertEqual(controller.state, .requiresApproval)
        XCTAssertTrue(controller.isOn)
        XCTAssertTrue(controller.requiresReview)
        XCTAssertTrue(controller.detailText.contains("System Settings"))
        XCTAssertEqual(service.registerCount, 1)
        XCTAssertEqual(service.unregisterCount, 0)
        controller.setEnabled(false)
        XCTAssertEqual(controller.state, .off)
        XCTAssertFalse(controller.isOn)
        XCTAssertEqual(service.unregisterCount, 1)
        controller.setEnabled(false)
        XCTAssertEqual(service.unregisterCount, 1)
        controller.refresh()
        XCTAssertEqual(controller.state, .off)
    }

    func testRecoveryReconcilesAlreadyRegisteredMissingJobAndRetry() {
        let service = LoginItemServiceDouble(status: .notRegistered)
        let controller = LoginItemController(service: service)
        service.status = .enabled
        service.registerError = .alreadyRegistered
        controller.setEnabled(true)
        XCTAssertEqual(controller.state, .enabled)
        XCTAssertTrue(controller.isOn)
        XCTAssertNil(controller.message)
        XCTAssertEqual(service.registerCount, 1)

        service.status = .enabled
        service.unregisterError = .jobNotFound
        service.status = .notRegistered
        controller.setEnabled(false)
        XCTAssertEqual(controller.state, .off)
        XCTAssertNil(controller.message)
        XCTAssertEqual(service.unregisterCount, 1)

        service.status = .notRegistered
        service.registerError = .unavailable
        controller.setEnabled(true)
        XCTAssertEqual(controller.state, .off)
        XCTAssertNotNil(controller.message)
        service.registerError = nil
        service.statusAfterRegister = .enabled
        controller.setEnabled(true)
        XCTAssertEqual(controller.state, .enabled)
        XCTAssertNil(controller.message)
        XCTAssertEqual(service.registerCount, 3)
    }

    func testDeniedRegistrationPreservesPendingStateAndDisableUnregistersOnce() {
        let service = LoginItemServiceDouble(status: .notRegistered)
        let controller = LoginItemController(service: service)
        service.status = .requiresApproval
        service.registerError = .deniedByUser
        service.statusAfterUnregister = .notRegistered
        controller.setEnabled(true)
        XCTAssertEqual(controller.state, .requiresApproval)
        XCTAssertEqual(controller.statusText, "Pending approval")
        XCTAssertTrue(controller.isOn)
        XCTAssertTrue(controller.requiresReview)
        XCTAssertNotNil(controller.message)
        XCTAssertEqual(controller.message?.contains("System Settings"), true)
        XCTAssertEqual(service.registerCount, 1)
        XCTAssertEqual(service.unregisterCount, 0)

        controller.setEnabled(false)
        XCTAssertEqual(service.status, .notRegistered)
        XCTAssertEqual(controller.state, .off)
        XCTAssertFalse(controller.isOn)
        XCTAssertFalse(controller.requiresReview)
        XCTAssertNil(controller.message)
        XCTAssertEqual(service.unregisterCount, 1)
    }
}
