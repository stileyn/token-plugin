import Foundation

struct QuotaConnection: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let disclosure: String
    let fallback: String
    let expectedIdentity: QuotaIdentity?
    let verifiedIdentity: QuotaIdentity?
    let clientBinding: QuotaCLIBinding?

    var isVerified: Bool {
        self.expectedIdentity != nil && self.expectedIdentity == self.verifiedIdentity
    }
}
