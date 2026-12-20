import Foundation
import LocalAuthentication
import Security

struct QuotaKeychain: Sendable {
    let bundleIdentifier: String?

    var store: QuotaSecretStore {
        QuotaSecretStore(
            save: { key, entry in
                try await Self.perform {
                    var query = try self.query(entry)
                    query[kSecValueData as String] = Data(key.value.utf8)
                    query[kSecAttrAccessible as String] =
                        kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                    let status = SecItemAdd(query as CFDictionary, nil)
                    guard status == errSecSuccess else {
                        throw status == errSecDuplicateItem
                            ? QuotaSecretFailure.duplicate : .unavailable
                    }
                }
            },
            read: { entry in
                try Task.checkCancellation()
                let data: Data = try await Self.perform {
                    var query = try self.query(entry)
                    query[kSecReturnData as String] = true
                    query[kSecMatchLimit as String] = kSecMatchLimitOne
                    var result: CFTypeRef?
                    let status = SecItemCopyMatching(query as CFDictionary, &result)
                    guard status == errSecSuccess, let data = result as? Data else {
                        throw status == errSecItemNotFound
                            ? QuotaSecretFailure.notFound : .unavailable
                    }
                    return data
                }
                try Task.checkCancellation()
                guard let value = String(data: data, encoding: .utf8) else {
                    throw QuotaSecretFailure.unavailable
                }
                return try QuotaAPIKey(id: entry.id, value: value)
            },
            forget: { entry in
                try await Self.perform {
                    let status = SecItemDelete(try self.query(entry) as CFDictionary)
                    guard status == errSecSuccess || status == errSecItemNotFound else {
                        throw QuotaSecretFailure.unavailable
                    }
                }
            }
        )
    }

    private static func perform<Value: Sendable>(
        _ action: @escaping @Sendable () throws -> Value
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                do { continuation.resume(returning: try action()) } catch {
                    continuation.resume(throwing: error as? QuotaSecretFailure ?? .unavailable)
                }
            }
        }
    }

    private func query(_ entry: QuotaSavedKey) throws -> [String: Any] {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else {
            throw QuotaSecretFailure.unavailable
        }
        let context = LAContext()
        context.interactionNotAllowed = true
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: bundleIdentifier + ".quota." + entry.kind.rawValue,
            kSecAttrAccount as String: entry.id.uuidString,
            kSecAttrGeneric as String: Data(entry.creation.uuidString.utf8),
            kSecAttrSynchronizable as String: false,
            kSecUseDataProtectionKeychain as String: true,
            kSecUseAuthenticationContext as String: context,
        ]
    }
}
