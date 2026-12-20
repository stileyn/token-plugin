import Foundation

enum KimiQuotaRegion: String, CaseIterable, Identifiable, Sendable {
    case china = "mainland-cn"
    case international = "global"

    var id: String { self.rawValue }
    var host: String { self == .china ? "api.kimi.com" : "api.kimi.ai" }
    var name: String { self == .china ? "China" : "International" }
}

private struct KimiQuotaUser: Decodable {
    private enum CodingKeys: String, CodingKey {
        case identifier = "user_id"
    }

    let identifier: String
}

private struct KimiQuotaWorkspace: Decodable {
    struct Business: Decodable {
        let id: String
        let status: String
    }

    let type: String
    let current: Bool
    let business: Business?

    func verifiedKey() throws -> String {
        switch self.type {
        case "personal":
            guard self.business == nil else { throw QuotaFailure.authenticationRequired }
            return "personal"

        case "business":
            guard let business,
                !business.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                !self.current || business.status == "STATUS_ACTIVE"
            else { throw QuotaFailure.authenticationRequired }
            return "business/" + business.id

        default:
            throw QuotaFailure.authenticationRequired
        }
    }
}

private struct KimiQuotaWorkspaces: Decodable {
    let workspaces: [KimiQuotaWorkspace]
}

enum KimiQuotaIdentity {
    static func decode(
        user: Data,
        workspaces: Data,
        region: KimiQuotaRegion
    ) throws -> QuotaIdentity {
        guard let account = try? JSONDecoder().decode(KimiQuotaUser.self, from: user),
            let response = try? JSONDecoder().decode(KimiQuotaWorkspaces.self, from: workspaces)
        else { throw QuotaFailure.authenticationRequired }
        var seen: Set<String> = []
        var current: String?
        for workspace in response.workspaces {
            let key = try workspace.verifiedKey()
            guard seen.insert(key).inserted else { throw QuotaFailure.authenticationRequired }
            if workspace.current {
                guard current == nil else { throw QuotaFailure.authenticationRequired }
                current = key
            }
        }
        guard let current else { throw QuotaFailure.authenticationRequired }
        return try QuotaIdentity(
            providerID: "kimi",
            accountID: account.identifier,
            workspaceID: region.rawValue + "/" + current
        )
    }
}
