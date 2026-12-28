import Foundation
import Security

nonisolated enum KeychainService {
    private static let serviceName = "com.tsubuzaki.Symphony"

    enum Key: String {
        case issuerID = "issuer_id"
        case keyID = "key_id"
        case privateKey = "private_key"
        case githubToken = "github_token"
        case accounts = "accounts"
        case selectedAccount = "selected_account"
        case githubAccounts = "github_accounts"
        case playAccounts = "play_accounts"
    }

    static let legacyKeys: [Key] = [.issuerID, .keyID, .privateKey]

    nonisolated static func save(_ value: String, for key: Key) throws {
        guard let data = value.data(using: .utf8) else { return }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key.rawValue
        ]
        let values: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        // Updating in place keeps the stored accounts if the write fails.
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(values) { _, value in value } as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw KeychainError.saveFailed(status)
        }
    }

    nonisolated static func load(for key: Key) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeychainError.loadFailed(status)
        }

        guard let value = String(data: data, encoding: .utf8) else { throw KeychainError.invalidData }
        return value
    }

    nonisolated static func delete(for key: Key) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key.rawValue
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.saveFailed(status)
        }
    }

    nonisolated static func save(_ value: some Encodable, for key: Key) throws {
        try save(String(decoding: JSONEncoder().encode(value), as: UTF8.self), for: key)
    }

    nonisolated static func load<T: Decodable>(_ type: T.Type, for key: Key) throws -> T? {
        guard let string = try load(for: key) else { return nil }
        do {
            return try JSONDecoder().decode(type, from: Data(string.utf8))
        } catch {
            throw KeychainError.invalidData
        }
    }

    nonisolated static func deleteAppStoreAccounts() {
        for key in legacyKeys + [.accounts, .selectedAccount] {
            try? delete(for: key)
        }
    }

    nonisolated static func deleteLegacyCredentials() {
        for key in legacyKeys {
            try? delete(for: key)
        }
    }

    // MARK: - Accounts

    nonisolated static func saveAccounts(_ accounts: [Account], selectedID: UUID?) {
        if let data = try? JSONEncoder().encode(accounts),
           let string = String(data: data, encoding: .utf8) {
            try? save(string, for: .accounts)
        }
        if let selectedID {
            try? save(selectedID.uuidString, for: .selectedAccount)
        } else {
            try? delete(for: .selectedAccount)
        }
    }

    nonisolated static func loadAccounts() throws -> [Account]? {
        guard let string = try load(for: .accounts),
              let data = string.data(using: .utf8),
              let accounts = try? JSONDecoder().decode([Account].self, from: data) else {
            return nil
        }
        return accounts
    }

    nonisolated static func loadSelectedAccountID() throws -> UUID? {
        guard let string = try load(for: .selectedAccount) else { return nil }
        return UUID(uuidString: string)
    }
}

nonisolated enum KeychainError: LocalizedError {
    case invalidData
    case saveFailed(OSStatus)
    case loadFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalidData:
            return String(localized: "Could not read the saved accounts.")
        case .saveFailed(let status):
            return "Failed to save to Keychain (status: \(status))"
        case .loadFailed(errSecInteractionNotAllowed):
            return "Your accounts can't be read while the device is locked. Unlock it and try again."
        case .loadFailed(let status):
            return "Failed to read from Keychain (status: \(status))"
        }
    }
}
