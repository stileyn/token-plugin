import Foundation

enum LocalSourceListError: Error, Equatable {
    case unsupportedVersion
    case invalidStores
}

struct LocalHistoryStore: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let bookmark: Data
    let isEnabled: Bool
}

struct LocalSourceList: Codable, Equatable, Sendable {
    private enum CodingKeys: CodingKey {
        case version
        case stores
        case bookmark
        case isEnabled
    }

    private static let currentVersion = 1
    let stores: [LocalHistoryStore]
    let isLegacy: Bool

    init(stores: [LocalHistoryStore], isLegacy: Bool) throws {
        guard Set(stores.map(\.id)).count == stores.count,
            !isLegacy || stores.count == 1
        else { throw LocalSourceListError.invalidStores }
        self.stores = stores
        self.isLegacy = isLegacy
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if values.contains(.version) {
            guard try values.decode(Int.self, forKey: .version) == Self.currentVersion else {
                throw LocalSourceListError.unsupportedVersion
            }
            guard !values.contains(.bookmark), !values.contains(.isEnabled) else {
                throw LocalSourceListError.invalidStores
            }
            try self.init(
                stores: values.decode([LocalHistoryStore].self, forKey: .stores), isLegacy: false
            )
        } else {
            guard !values.contains(.stores) else { throw LocalSourceListError.invalidStores }
            let store = try LocalHistoryStore(
                id: UUID(),
                bookmark: values.decode(Data.self, forKey: .bookmark),
                isEnabled: values.decode(Bool.self, forKey: .isEnabled)
            )
            try self.init(stores: [store], isLegacy: true)
        }
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        if self.isLegacy, let store = self.stores.first {
            try values.encode(store.bookmark, forKey: .bookmark)
            try values.encode(store.isEnabled, forKey: .isEnabled)
        } else {
            try values.encode(Self.currentVersion, forKey: .version)
            try values.encode(self.stores, forKey: .stores)
        }
    }
}
