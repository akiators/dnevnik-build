import Foundation

/// Модель ответа `/authorizations/*` — пара access/refresh.
/// Имена полей реконструированы по Swift-моделям оригинала
/// (`accessToken`/`refreshToken`); при первом реальном прогоне сверить.
struct AuthTokenResponse: Codable {
    let accessToken: String
    let refreshToken: String?
}

enum AuthServiceError: LocalizedError {
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Некорректный ответ сервера авторизации"
        }
    }
}

/// Авторизация Дневник.ру. Классического OAuth2 нет — собственная REST-схема
/// `/authorizations/*` (доказано статическим анализом оригинала).
/// clientIdentifier/clientSecret в оригинале не захардкожены — доставляются
/// targets-конфигом; контракт тела запроса требует сверки при первом прогоне,
/// поэтому все поля тела собраны в одном месте `RequestContracts`.
enum AuthService {

    /// Вход по логину/паролю: POST `/authorizations/bycredentials`.
    static func login(username: String, password: String) async throws {
        let body = RequestContracts.byCredentials(username: username, password: password)
        let data = try await APIClient.shared.request(
            path: "authorizations/bycredentials",
            method: "POST",
            body: body,
            headers: ["Content-Type": "application/json"],
            authorized: false
        )
        let tokens = try decode(data)
        try? KeychainStore.shared.set(username, for: SecureKeys.username)
        saveTokens(tokens)
    }

    /// Обновление access-токена: POST `/authorizations/byrefreshtoken`.
    static func refreshTokens() async throws -> Bool {
        guard let refresh = KeychainStore.shared.get(SecureKeys.refreshToken) else { return false }
        do {
            let body = RequestContracts.byRefreshToken(refreshToken: refresh)
            let data = try await APIClient.shared.request(
                path: "authorizations/byrefreshtoken",
                method: "POST",
                body: body,
                headers: ["Content-Type": "application/json"],
                authorized: false
            )
            saveTokens(try decode(data))
            return true
        } catch {
            // Рефреш не удался — сессия недействительна.
            KeychainStore.shared.removeAll()
            return false
        }
    }

    /// Вход по одноразовому токену (диплинк `/login/by-one-time-token`).
    static func loginByOneTimeToken(_ token: String) async throws {
        let data = try await APIClient.shared.request(
            path: "authorizations/by-one-time-token",
            method: "POST",
            body: RequestContracts.byOneTimeToken(token: token),
            headers: ["Content-Type": "application/json"],
            authorized: false
        )
        saveTokens(try decode(data))
    }

    /// Вход по QR: POST `/authorizations/by-qr-code`.
    static func loginByQRCode(_ code: String) async throws {
        let data = try await APIClient.shared.request(
            path: "authorizations/by-qr-code",
            method: "POST",
            body: RequestContracts.byQRCode(code: code),
            headers: ["Content-Type": "application/json"],
            authorized: false
        )
        saveTokens(try decode(data))
    }

    /// ЕСИА (Госуслуги): веб-поток выдаёт esiaTicket, по нему — POST `/authorizations/esia`.
    /// Поток запускает AuthWebFlow; здесь только обмен билета.
    static func loginByEsiaTicket(_ ticket: String) async throws {
        let data = try await APIClient.shared.request(
            path: "authorizations/esia",
            method: "POST",
            body: RequestContracts.byEsia(ticket: ticket),
            headers: ["Content-Type": "application/json"],
            authorized: false
        )
        saveTokens(try decode(data))
    }

    /// Список связанных аккаунтов (мультиаккаунт, переключение детей).
    static func linkedUsers() async throws -> Data {
        try await APIClient.shared.request(path: "multi-account-linked-users")
    }

    private static func decode(_ data: Data) throws -> AuthTokenResponse {
        guard let tokens = try? JSONDecoder().decode(AuthTokenResponse.self, from: data) else {
            throw AuthServiceError.invalidResponse
        }
        return tokens
    }

    private static func saveTokens(_ tokens: AuthTokenResponse) {
        try? KeychainStore.shared.set(tokens.accessToken, for: SecureKeys.accessToken)
        if let refresh = tokens.refreshToken {
            try? KeychainStore.shared.set(refresh, for: SecureKeys.refreshToken)
        }
        Task { @MainActor in
            AppSession.shared.storeTokens(access: tokens.accessToken, refresh: tokens.refreshToken, tokenType: nil)
        }
    }
}

/// Тела запросов авторизации собраны в одном месте: имена полей
/// реконструированы (в бинарнике тел нет). Правка в одном месте — после
/// первой mitmproxy-сверки с оригиналом.
enum RequestContracts {
    static func byCredentials(username: String, password: String) -> Data? {
        // Поле client identifier/secret отсутствует в бинарнике (targets).
        // Если сервер их требует — добавить здесь.
        let object: [String: Any] = [
            "username": username,
            "password": password,
        ]
        return try? JSONSerialization.data(withJSONObject: object)
    }

    static func byRefreshToken(refreshToken: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["refreshToken": refreshToken])
    }

    static func byOneTimeToken(token: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["oneTimeToken": token])
    }

    static func byQRCode(code: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["code": code])
    }

    static func byEsia(ticket: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["esiaTicket": ticket])
    }
}
