import Foundation

/// Ответ `/authorizations/*` — пара access/refresh.
struct AuthTokenResponse: Codable {
    let accessToken: String
    let refreshToken: String?
}

enum AuthServiceError: LocalizedError {
    case invalidResponse
    case esiaTicketMissing

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Некорректный ответ сервера авторизации"
        case .esiaTicketMissing: return "Не получен билет ЕСИА"
        }
    }
}

/// Авторизация Дневник.ру. Контракты сверены живыми пробами 2026-11-29
/// (analysis/live_api_probe.md), статусы помечены у каждого метода.
enum AuthService {

    /// VERIFIED (частично): POST `/v2/authorizations/bycredentials` — сервер принял
    /// тело с полями `userName`/`password` и вернул 403 authorizationFailed
    /// («Ошибка в логине или пароле») для несуществующего аккаунта — контракт
    /// запроса подтверждён самим сервером; форма успешного ответа (пара токенов)
    /// проверяется реальным входом на устройстве.
    static func login(username: String, password: String) async throws {
        let body = RequestContracts.byCredentials(username: username, password: password)
        let data = try await APIClient.shared.request(
            area: .authV2,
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

    /// VERIFIED (маршрут): POST `/mobile/v10/authorizations/byrefreshtoken` —
    /// сервер вернул 403 invalid_grant (OAuth-грант-контроллер) на пробный
    /// refreshToken: поле распознано, маршрут жив. Успешный обмен — на устройстве.
    static func refreshTokens() async throws -> Bool {
        guard let refresh = KeychainStore.shared.get(SecureKeys.refreshToken) else { return false }
        do {
            let body = RequestContracts.byRefreshToken(refreshToken: refresh)
            let data = try await APIClient.shared.request(
                area: .mobile,
                path: "authorizations/byrefreshtoken",
                method: "POST",
                body: body,
                headers: ["Content-Type": "application/json"],
                authorized: false
            )
            saveTokens(try decode(data))
            return true
        } catch {
            KeychainStore.shared.removeAll()
            return false
        }
    }

    /// COMPILED (контракт частично): POST `/mobile/v10/authorizations/by-one-time-token`
    /// — сервер обработал тело `{"token":...}` и вернул бизнес-ошибку
    /// «Can't authorize user by one time token» (200). Форма успешного ответа — на устройстве.
    static func loginByOneTimeToken(_ token: String) async throws {
        let data = try await APIClient.shared.request(
            area: .mobile,
            path: "authorizations/by-one-time-token",
            method: "POST",
            body: RequestContracts.byOneTimeToken(token: token),
            headers: ["Content-Type": "application/json"],
            authorized: false
        )
        saveTokens(try decode(data))
    }

    /// COMPILED (контракт частично): POST `/mobile/v10/authorizations/by-qr-code` —
    /// сервер признал имя поля `tokenRequest` (400 Invalid tokenRequest на пробные
    /// значения); валидное значение появится при первом реальном скане QR.
    static func loginByQRCode(_ code: String) async throws {
        let data = try await APIClient.shared.request(
            area: .mobile,
            path: "authorizations/by-qr-code",
            method: "POST",
            body: RequestContracts.byQRCode(code: code),
            headers: ["Content-Type": "application/json"],
            authorized: false
        )
        saveTokens(try decode(data))
    }

    /// COMPILED: POST `/mobile/v10/authorizations/esia` — сервер назвал
    /// обязательный параметр `user` (400 parameterInvalid); полный состав
    /// тела уточняется первым реальным ЕСИА-входом.
    static func loginByEsiaTicket(_ ticket: String, user: String) async throws {
        let data = try await APIClient.shared.request(
            area: .mobile,
            path: "authorizations/esia",
            method: "POST",
            body: RequestContracts.byEsia(ticket: ticket, user: user),
            headers: ["Content-Type": "application/json"],
            authorized: false
        )
        saveTokens(try decode(data))
    }

    /// VERIFIED: GET `/mobile/v10/authorizations/esia/regions` — 200 с реальными
    /// регионами (`regionId` + `esiaUrl` на aisgu-esia.dnevnik.ru) без токена.
    static func esiaRegions() async throws -> [EsiaRegion] {
        let data = try await APIClient.shared.request(
            area: .mobile,
            path: "authorizations/esia/regions",
            authorized: false
        )
        let decoder = JSONDecoder()
        if let wrapped = try? decoder.decode(EsiaRegionsResponse.self, from: data) {
            return wrapped.regions
        }
        return []
    }

    /// VERIFIED (маршрут): GET `/mobile/v10/multi-account-linked-users` — 401 tokenRequired.
    static func linkedUsers() async throws -> Data {
        try await APIClient.shared.request(area: .mobile, path: "multi-account-linked-users")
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

/// VERIFIED: ответ esia/regions — реальные поля regionId/esiaUrl.
struct EsiaRegion: Codable, Identifiable, Hashable {
    let regionId: Int
    let esiaUrl: String?

    var id: Int { regionId }
    var displayName: String { "Регион \(regionId)" }
    var webAuthURL: URL? { esiaUrl.flatMap(URL.init(string:)) }
}

struct EsiaRegionsResponse: Codable {
    let regions: [EsiaRegion]
}

/// Тела запросов. Помечены статусом верификации каждого поля.
enum RequestContracts {
    /// VERIFIED: сервер сам назвал обязательное поле `userName` (400 parameterInvalid).
    static func byCredentials(username: String, password: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: [
            "userName": username,
            "password": password,
        ])
    }

    /// VERIFIED (маршрут): refreshToken распознан контроллером (invalid_grant).
    static func byRefreshToken(refreshToken: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["refreshToken": refreshToken])
    }

    /// COMPILED: сервер обработал поле `token` (бизнес-ошибка вместо валидации).
    static func byOneTimeToken(token: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["token": token])
    }

    /// COMPILED: имя поля tokenRequest подтверждено валидацией сервера.
    static func byQRCode(code: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["tokenRequest": code])
    }

    /// COMPILED: сервер требует параметр `user` (400 parameterInvalid "user").
    static func byEsia(ticket: String, user: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: [
            "user": user,
            "esiaTicket": ticket,
        ])
    }
}
