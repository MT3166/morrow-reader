import Foundation
import Security

struct TranslationSettingsStore {
    private let service = "com.morrowreader.desktop.translation"
    private let namespace: String

    init(namespace: String = Bundle.main.bundleIdentifier ?? "com.morrowreader.desktop") {
        self.namespace = namespace
    }

    func configuration(for provider: TranslationProvider) throws -> TranslationSettings {
        var query = keychainQuery(for: provider)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return .init() }
        guard status == errSecSuccess, let data = item as? Data else { throw KeychainFailure() }
        return try JSONDecoder().decode(TranslationSettings.self, from: data)
    }

    func save(_ configuration: TranslationSettings, for provider: TranslationProvider) throws {
        let query = keychainQuery(for: provider)
        let value = try JSONEncoder().encode(configuration)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: value] as CFDictionary)
        if status == errSecItemNotFound {
            var entry = query
            entry[kSecValueData as String] = value
            guard SecItemAdd(entry as CFDictionary, nil) == errSecSuccess else { throw KeychainFailure() }
        } else if status != errSecSuccess {
            throw KeychainFailure()
        }
    }

    private func keychainQuery(for provider: TranslationProvider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: "\(namespace).\(provider.rawValue)"]
    }

    struct KeychainFailure: Error {}
}
