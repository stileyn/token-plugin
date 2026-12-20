import Foundation
import Testing

@MainActor
struct QuotaConsentTests {
    @Test
    func consentIsDefaultOffAndRestoresOnlyForMatchingVerifiedBinding() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let preferences = QuotaConsentPreferences(defaults: context.defaults)
        let identity = try QuotaIdentity(
            providerID: "synthetic",
            accountID: "first",
            workspaceID: nil
        )
        let connection = self.connection(UUID(), expected: identity, verified: identity)
        #expect(!preferences.enabled(for: connection))
        try preferences.save(true, for: connection)
        #expect(preferences.enabled(for: connection))
        let unverified = self.connection(connection.id, expected: identity, verified: nil)
        #expect(!preferences.enabled(for: unverified))
        let idOnly = self.connection(connection.id, expected: nil, verified: nil)
        #expect(!preferences.enabled(for: idOnly))
        let changed = try QuotaIdentity(
            providerID: "synthetic",
            accountID: "second",
            workspaceID: nil
        )
        #expect(
            !preferences.enabled(
                for: self.connection(connection.id, expected: identity, verified: changed)
            )
        )
        preferences.remove(connection.id)
        #expect(!preferences.enabled(for: connection))
        #expect(
            !preferences.enabled(
                for: self.connection(UUID(), expected: identity, verified: identity)
            )
        )
    }

    @Test
    func invalidValuesStayOffAndStoredPayloadContainsOnlyConsent() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let preferences = QuotaConsentPreferences(defaults: context.defaults)
        let identity = try QuotaIdentity(
            providerID: "synthetic",
            accountID: "private-fixture-account",
            workspaceID: nil
        )
        let connection = self.connection(UUID(), expected: identity, verified: identity)
        try preferences.save(true, for: connection)
        let stored = context.defaults.persistentDomain(forName: context.name) ?? [:]
        #expect(stored.count == 1)
        let data = try #require(stored.values.first as? Data)
        #expect(String(data: data, encoding: .utf8) == "true")
        let key = try #require(stored.keys.first)
        context.defaults.set(Data("1".utf8), forKey: key)
        #expect(!preferences.enabled(for: connection))
        context.defaults.set("true", forKey: key)
        #expect(!preferences.enabled(for: connection))
        #expect(throws: QuotaFailure.authenticationRequired) {
            try preferences.save(
                true,
                for: self.connection(connection.id, expected: nil, verified: nil)
            )
        }
    }

    @Test
    func reportConsentIsSeparateDefaultOffAndRemovedWithConnection() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let preferences = QuotaConsentPreferences(defaults: context.defaults)
        let identity = try QuotaIdentity(
            providerID: "synthetic",
            accountID: "report-account",
            workspaceID: nil
        )
        let connection = self.connection(UUID(), expected: identity, verified: identity)
        let unverified = self.connection(connection.id, expected: identity, verified: nil)
        #expect(!preferences.reportsEnabled(for: connection))
        #expect(throws: QuotaFailure.authenticationRequired) {
            try preferences.saveReports(true, for: unverified)
        }
        try preferences.saveReports(true, for: connection)
        #expect(preferences.reportsEnabled(for: connection))
        #expect(!preferences.enabled(for: connection))
        try preferences.save(true, for: connection)
        #expect(preferences.enabled(for: connection))
        #expect(preferences.reportsEnabled(for: connection))
        try preferences.saveReports(false, for: connection)
        #expect(preferences.enabled(for: connection))
        #expect(!preferences.reportsEnabled(for: connection))
        try preferences.saveReports(true, for: connection)
        preferences.remove(connection.id)
        #expect(!preferences.enabled(for: connection))
        #expect(!preferences.reportsEnabled(for: connection))
        let stored = context.defaults.persistentDomain(forName: context.name) ?? [:]
        #expect(!stored.keys.contains { $0.hasPrefix("quota.limits.") })
        #expect(!stored.keys.contains { $0.hasPrefix("quota.reports.") })
        context.defaults.set("true", forKey: "quota.reports.\(connection.id.uuidString)")
        #expect(!preferences.reportsEnabled(for: connection))
    }

    private func connection(
        _ id: UUID,
        expected: QuotaIdentity?,
        verified: QuotaIdentity?
    ) -> QuotaConnection {
        QuotaConnection(
            id: id,
            name: "Synthetic provider",
            disclosure: "Synthetic transport only",
            fallback: "Open the provider usage page",
            expectedIdentity: expected,
            verifiedIdentity: verified,
            binding: nil
        )
    }
}
