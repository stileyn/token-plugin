import Foundation

struct QuotaSetupPresentation: Sendable {
    let isConnecting: Bool
    let isSavingKey: Bool
    let savedKeys: [QuotaSavedKey]
    let savedKeysIssue: String?
    let source: QuotaSetupSource?
    let status: String?
    let keyMessages: [UUID: String]
    let savedKeyMessages: [QuotaSavedKey: String]

    func message(source: QuotaSetupSource?) -> String? {
        self.source == source ? self.status : nil
    }

    func isConnecting(source: QuotaSetupSource) -> Bool {
        self.isConnecting && self.source == source
    }

    func keyStatus(_ state: QuotaConnectionState?) -> String? {
        guard let state else {
            return nil
        }
        return self.keyMessages[state.id] ?? (state.savedKey == nil ? nil : "Key saved")
    }

    func savedKeyStatus(_ entry: QuotaSavedKey) -> String? {
        self.savedKeyMessages[entry.cleanupIntent] ?? self.message(source: .saved(entry))
    }
}
