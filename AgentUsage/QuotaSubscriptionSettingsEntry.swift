import Foundation

struct QuotaSubscriptionSettingsEntry: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let localLabel: String
    let isHidden: Bool
    let isConnected: Bool
}
