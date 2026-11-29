import Foundation
import Security

/// Безопасное хранение токенов и чувствительных данных в iOS Keychain.
/// Пароли и токены никуда не логируются и не пишутся в UserDefaults.
///
/// Для доступа расширений (NSE) токены пишутся в общую группу
/// `$(TEAMID).ru.dnevnikprivate.shared`; Team ID подставляется сборкой
/// через Info.plist-ключ `DnevnikKeychainAccessGroup`. Без подписи
/// (unsigned CI-сборка) используется группа по умолчанию.
enum KeychainError: Error {
    case unexpectedStatus(OSStatus)
    case encoding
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

    /// Сохраняет значение, заменяя существующее.
    func set(_ value: String, for account: String) throws {
        guard let data = value.data(using: .utf8) else { throw KeychainError.encoding }

        var add = baseQuery(account: account)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let status = SecItemAdd(add as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let update = [kSecValueData as String: data] as CFDictionary
            let updateStatus = SecItemUpdate(baseQuery(account: account) as CFDictionary, update)
            guard updateStatus == errSecSuccess else { throw KeychainError.unexpectedStatus(updateStatus) }
        } else if status != errSecSuccess {
            throw KeychainError.unexpectedStatus(status)
        }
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

    func remove(_ account: String) {
        SecItemDelete(baseQuery(account: account) as CFDictionary)
    }

    /// Полная очистка при выходе из аккаунта.
    func removeAll() {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        SecItemDelete(query as CFDictionary)
    }
}

/// Имена ключей для токенов и данных авторизации.
enum SecureKeys {
    static let accessToken = "accessToken"
    static let refreshToken = "refreshToken"
    static let tokenType = "tokenType"
    static let username = "username"
}
