import Foundation

enum QuotaHTTPRoute: Sendable {
    case kimiAccount(KimiQuotaRegion)
    case kimiWorkspaces(KimiQuotaRegion)
    case kimiUsage(KimiQuotaRegion)
    case commandAccount
    case commandCredits(organization: String)
    case commandSubscription(organization: String)
    case commandUsageSummary(organization: String)

    private var host: String {
        switch self {
        case .kimiAccount(let region), .kimiWorkspaces(let region), .kimiUsage(let region):
            region.host

        case .commandAccount, .commandCredits, .commandSubscription, .commandUsageSummary:
            "api.commandcode.ai"
        }
    }

    private var path: String {
        switch self {
        case .kimiAccount:
            "/coding/v1/me"

        case .kimiWorkspaces:
            "/coding/v1/workspaces"

        case .kimiUsage:
            "/coding/v1/usages"

        case .commandAccount:
            "/v1/whoami"

        case .commandCredits:
            "/v1/billing/credits"

        case .commandSubscription:
            "/v1/billing/subscriptions"

        case .commandUsageSummary:
            "/v1/usage/summary"
        }
    }

    func url() throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = self.host
        components.path = self.path
        switch self {
        case .commandAccount:
            components.queryItems = [URLQueryItem(name: "limits", value: "1")]

        case .commandCredits(let organization), .commandSubscription(let organization),
            .commandUsageSummary(let organization):
            guard !organization.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw QuotaFailure.authenticationRequired
            }
            components.queryItems = [URLQueryItem(name: "orgId", value: organization)]
            components.percentEncodedQuery = components.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")

        case .kimiAccount, .kimiWorkspaces, .kimiUsage:
            break
        }
        guard let url = components.url else { throw QuotaFailure.invalidResponse }
        return url
    }
}
