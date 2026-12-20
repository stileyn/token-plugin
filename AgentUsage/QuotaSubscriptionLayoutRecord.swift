import Foundation

struct QuotaSubscriptionLayoutRecord: Codable, Equatable, Sendable {
    private enum CodingKeys: CodingKey {
        case version
        case order
        case hidden
    }

    static let currentVersion = 1
    let version: Int
    let order: [String]
    let hidden: [String]

    init(order: [String], hidden: [String]) {
        self.version = Self.currentVersion
        self.order = order
        self.hidden = hidden
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard try values.decode(Int.self, forKey: .version) == Self.currentVersion else {
            throw QuotaSubscriptionLayoutError.unsupportedVersion
        }
        self.version = Self.currentVersion
        self.order = try values.decode([String].self, forKey: .order)
        self.hidden = try values.decode([String].self, forKey: .hidden)
    }
}
