import Foundation
import Security

/// Secrets are resolved at send time. Implementations must never return a value
/// to logs or UI in a way that reveals it after entry.
nonisolated protocol SecretProviding: Sendable {
    var aliases: [String] { get }
    func value(for alias: String) -> String?
    func setValue(_ value: String, for alias: String) throws
    func deleteValue(for alias: String) throws
}

nonisolated enum SecretStoreError: Error, Equatable, LocalizedError {
    case saveFailed(OSStatus)
    case deleteFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .saveFailed(let status): return "Keychain save failed (status \(status))."
        case .deleteFailed(let status): return "Keychain delete failed (status \(status))."
        }
    }
}

/// Keychain-backed store. Service is the app's bundle identifier; account is alias.
nonisolated struct KeychainSecrets: SecretProviding {
    let service: String

    init(service: String = "local.vds.WebhookMux") {
        self.service = service
    }

    private func baseQuery(for alias: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: alias,
        ]
    }

    var aliases: [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let dictionaries = item as? [[String: Any]] else { return [] }
        return dictionaries.compactMap { $0[kSecAttrAccount as String] as? String }.sorted()
    }

    func value(for alias: String) -> String? {
        var query = baseQuery(for: alias)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func setValue(_ value: String, for alias: String) throws {
        let data = Data(value.utf8)
        var query = baseQuery(for: alias)
        query[kSecValueData as String] = data
        let addStatus = SecItemAdd(query as CFDictionary, nil)
        if addStatus == errSecSuccess { return }
        if addStatus == errSecDuplicateItem {
            let update: [String: Any] = [kSecValueData as String: data]
            let status = SecItemUpdate(baseQuery(for: alias) as CFDictionary, update as CFDictionary)
            guard status == errSecSuccess else { throw SecretStoreError.saveFailed(status) }
            return
        }
        throw SecretStoreError.saveFailed(addStatus)
    }

    func deleteValue(for alias: String) throws {
        let status = SecItemDelete(baseQuery(for: alias) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SecretStoreError.deleteFailed(status)
        }
    }
}

/// In-memory provider used by tests; never touches the real Keychain.
nonisolated final class MockSecrets: SecretProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: String]

    init(_ initial: [String: String] = [:]) {
        self.storage = initial
    }

    var aliases: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage.keys.sorted()
    }

    func value(for alias: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage[alias]
    }

    func setValue(_ value: String, for alias: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage[alias] = value
    }

    func deleteValue(for alias: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: alias)
    }
}
