import Combine
import Foundation
import ServiceManagement

enum LoginItemServiceStatus: Equatable, Sendable {
    case notRegistered
    case enabled
    case requiresApproval
    case notFound
}

enum LoginItemServiceFailure: Error, Equatable, Sendable {
    case deniedByUser
    case alreadyRegistered
    case jobNotFound
    case unavailable
}

@MainActor
protocol LoginItemService: AnyObject {
    var status: LoginItemServiceStatus { get }

    func register() throws
    func unregister() throws
    func openSystemSettings()
}

@MainActor
final class SystemLoginItemService: LoginItemService {
    private let service: SMAppService

    var status: LoginItemServiceStatus {
        switch self.service.status {
        case .notRegistered:
            .notRegistered

        case .enabled:
            .enabled

        case .requiresApproval:
            .requiresApproval

        case .notFound:
            .notFound

        @unknown default:
            .notFound
        }
    }

    init() {
        self.service = .mainApp
    }

    init(service: SMAppService) {
        self.service = service
    }

    private static func failure(for error: any Error) -> LoginItemServiceFailure {
        let code = (error as NSError).code
        if code == kSMErrorLaunchDeniedByUser {
            return .deniedByUser
        }
        if code == kSMErrorAlreadyRegistered {
            return .alreadyRegistered
        }
        if code == kSMErrorJobNotFound {
            return .jobNotFound
        }
        return .unavailable
    }

    func register() throws {
        do {
            try self.service.register()
        } catch {
            throw Self.failure(for: error)
        }
    }

    func unregister() throws {
        do {
            try self.service.unregister()
        } catch {
            throw Self.failure(for: error)
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

enum LoginItemState: Equatable, Sendable {
    case off
    case enabled
    case requiresApproval
    case denied
    case unavailable
}

@MainActor
final class LoginItemController: ObservableObject {
    private static let deniedGuidance =
        "macOS denied login launch. Review Agent Usage in System Settings → "
        + "General → Login Items & Extensions, then try again or refresh."
    @Published private(set) var state: LoginItemState
    @Published private(set) var message: String?
    private let service: any LoginItemService

    var isOn: Bool {
        self.state == .enabled || self.state == .requiresApproval
    }

    var statusText: String {
        switch self.state {
        case .off:
            "Off"

        case .enabled:
            "On"

        case .requiresApproval:
            "Pending approval"

        case .denied:
            "Denied"

        case .unavailable:
            "Unavailable"
        }
    }

    var detailText: String {
        switch self.state {
        case .off:
            "Agent Usage does not start automatically. Disabling or enabling changes only this app."

        case .enabled:
            "macOS launches Agent Usage when you sign in. Disable here to remove only this app's login item."

        case .requiresApproval:
            "Approve Agent Usage in System Settings → General → Login Items & Extensions, then refresh status."

        case .denied:
            Self.deniedGuidance

        case .unavailable:
            "Login launch is unavailable for this app bundle. Refresh status after updating or reinstalling the app."
        }
    }

    var requiresReview: Bool {
        self.state == .requiresApproval || self.state == .denied
    }

    convenience init() {
        self.init(service: SystemLoginItemService())
    }

    init(service: any LoginItemService) {
        self.service = service
        self.state = Self.map(service.status)
    }

    private static func map(_ status: LoginItemServiceStatus) -> LoginItemState {
        switch status {
        case .notRegistered:
            .off

        case .enabled:
            .enabled

        case .requiresApproval:
            .requiresApproval

        case .notFound:
            .unavailable
        }
    }

    func refresh() {
        self.message = nil
        self.state = Self.map(self.service.status)
    }

    func setEnabled(_ enabled: Bool) {
        self.message = nil
        if enabled {
            self.enable()
        } else {
            self.disable()
        }
    }

    func openSystemSettings() {
        self.service.openSystemSettings()
    }

    private func enable() {
        if self.isOn {
            self.refresh()
            return
        }
        do {
            try self.service.register()
            self.state = Self.map(self.service.status)
            if self.state == .off {
                self.message = "Login launch could not be enabled. Try again."
            }
        } catch let failure as LoginItemServiceFailure {
            self.state = Self.map(self.service.status)
            switch failure {
            case .deniedByUser:
                if self.state == .enabled || self.state == .requiresApproval {
                    self.message = Self.deniedGuidance
                } else {
                    self.state = .denied
                }

            case .alreadyRegistered:
                if !self.isOn {
                    self.message = "Login launch could not be enabled. Try again."
                }

            default:
                self.message = "Login launch could not be enabled. Try again."
            }
        } catch {
            self.state = Self.map(self.service.status)
            self.message = "Login launch could not be enabled. Try again."
        }
    }

    private func disable() {
        guard self.isOn else {
            self.refresh()
            return
        }
        do {
            try self.service.unregister()
            self.state = Self.map(self.service.status)
            if self.isOn {
                self.message = "Login launch could not be disabled. Try again."
            }
        } catch let failure as LoginItemServiceFailure {
            self.state = Self.map(self.service.status)
            if failure != .jobNotFound {
                self.message = "Login launch could not be disabled. Try again."
            }
        } catch {
            self.state = Self.map(self.service.status)
            self.message = "Login launch could not be disabled. Try again."
        }
    }
}
