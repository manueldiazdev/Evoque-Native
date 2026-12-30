import Foundation
import Security

/// Each service owns a separate set of generic-password items.
struct KeychainStore: Sendable {
    let service: String

    func read(account: String) throws -> Data? {
        var query = item(account)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = value as? Data else { throw KeychainError(status: errSecDecode) }
        return data
    }

    func write(_ data: Data, account: String) throws {
        let query = item(account)
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let insert = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        if insert == errSecDuplicateItem {
            try check(SecItemUpdate(query as CFDictionary, attributes as CFDictionary))
        } else {
            try check(insert)
        }
    }

    func remove(account: String) throws {
        let status = SecItemDelete(item(account) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func item(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    private struct KeychainError: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            SecCopyErrorMessageString(status, nil) as String? ?? "Could not access the Keychain."
        }
    }
}
