import AppKit
import XCTest

@MainActor
extension UITestDriver {
    func hasSameLaunchedProcess() -> Bool {
        if var ownership = self.destinationOwnership {
            let valid = ownership.validate(
                self.runningApplications(at: ownership.expectedBundleURL)
            )
            self.destinationOwnership = ownership
            return valid
        }
        guard self.isAssistedRun else {
            return true
        }
        guard var ownership = self.assistedOwnership else {
            return false
        }
        let valid = ownership.validate(self.currentAssistedProcesses())
        self.assistedOwnership = ownership
        return valid
    }

    func removeAssistedConfirmation() {
        if let url = self.assistedConfirmationURL {
            try? FileManager.default.removeItem(at: url)
        }
        self.assistedConfirmationURL = nil
    }

    private func runningApplications(at url: URL) -> [AssistedProcessReference] {
        guard let identifier = Bundle(url: url)?.bundleIdentifier else {
            return []
        }
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .filter { !$0.isTerminated }
            .map { application in
                AssistedProcessReference(
                    processIdentifier: application.processIdentifier,
                    bundleURL: application.bundleURL,
                    launchDate: application.launchDate,
                    identity: application,
                    terminated: { application.isTerminated },
                    sameInstance: { first, second in
                        guard let firstApplication = first as? NSRunningApplication,
                            let secondApplication = second as? NSRunningApplication
                        else {
                            return false
                        }
                        return firstApplication.isEqual(secondApplication)
                    }
                )
            }
    }

    private func currentAssistedProcesses() -> [AssistedProcessReference] {
        guard let url = self.assistedApplicationURL else {
            return []
        }
        return self.runningApplications(at: url)
    }
}
