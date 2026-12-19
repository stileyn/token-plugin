import Foundation

enum LocalSourceListError: Error, Equatable {
    case unsupportedVersion
    case invalidStores
}

struct LocalHistoryStoreKey: Hashable, Sendable {
    let kind: LocalHistorySource
    let id: UUID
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
                stores: values.decode([LocalHistoryStore].self, forKey: .stores),
                isLegacy: false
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

    static func adding(
        _ store: LocalHistoryStore,
        to existing: [LocalHistoryStore]
    ) throws -> [LocalHistoryStore] {
        var updated = existing
        if let index = updated.firstIndex(where: { $0.id == store.id }) {
            updated[index] = store
        } else {
            updated.append(store)
        }
        return try Self(stores: updated, isLegacy: false).stores
    }

    func settingEnabled(_ enabled: Bool, id: UUID) throws -> Self? {
        guard let index = self.stores.firstIndex(where: { $0.id == id }),
            self.stores[index].isEnabled != enabled
        else { return nil }
        var updated = self.stores
        let prior = updated[index]
        updated[index] = LocalHistoryStore(
            id: prior.id,
            bookmark: prior.bookmark,
            isEnabled: enabled
        )
        return try Self(stores: updated, isLegacy: false)
    }

    func hasSamePreferences(as other: Self) -> Bool {
        guard self.isLegacy, other.isLegacy else {
            return self == other
        }
        return self.stores.first?.bookmark == other.stores.first?.bookmark
            && self.stores.first?.isEnabled == other.stores.first?.isEnabled
    }

    func encode(to encoder: any Encoder) throws {
        if self.isLegacy, let store = self.stores.first {
            try LocalSourceSelection(bookmark: store.bookmark, isEnabled: store.isEnabled)
                .encode(to: encoder)
        } else {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(Self.currentVersion, forKey: .version)
            try values.encode(self.stores, forKey: .stores)
        }
    }
}
