import Foundation
import Security

/// Минимальные общие типы, дублированные в таргет расширения
/// (расширение компилируется изолированно от приложения).

enum SecureKeys {
    static let accessToken = "accessToken"
    static let refreshToken = "refreshToken"
    static let username = "username"
}

struct KeychainStore {
    static let shared = KeychainStore()

    private let service = "ru.dnevnikprivate.tokens"

    /// Общая группа расширений, если подписана сборка (иначе nil).
    private var accessGroup: String? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DnevnikKeychainAccessGroup") as? String,
              !group.isEmpty, group.hasPrefix(".") == false else { return nil }
        return group
    }

    private func baseQuery(account: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    func get(_ account: String) -> String? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

enum APIClient {
    static let apiBase = URL(string: "https://api.dnevnik.ru/mobile/v10")!
}
