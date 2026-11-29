import Foundation

/// Клиент API Дневник.ру. Только URLSession, без сторонних библиотек.
///
/// Топология подтверждена живыми пробами 2026-11-29 (см. analysis/live_api_probe.md):
/// - Авторизация по логину/паролю: `https://api.dnevnik.ru/v2/authorizations/bycredentials`
///   (сервер сам назвал поле `userName` в ошибке 400 parameterInvalid).
/// - Мобильная зона `https://api.dnevnik.ru/mobile/v10/...`: refresh, push, чаты,
///   ЕСИА-регионы (200 с реальными esiaUrl), linked-users — ответы `tokenRequired`
///   подтверждают существование маршрутов и требование Bearer.
/// - Дневниковая группа (diary-native-widget и др.) в живых пробах не найдена ни
///   в v2, ни в mobile/v7–v10 — её базовый адрес приходит в targets-конфиге после
///   авторизации; база вынесена в `APIArea.diary` (одна правка после mitmproxy).
///
/// Токены не логируются. Аналитических запросов клиент не выполняет.
final class APIClient {
    static let shared = APIClient()

    static let appVersion = "10.5.8"

    /// Зоны API с подтверждёнными базами.
    enum Area {
        /// Легаси-авторизация по логину/паролю (подтверждено живой пробой).
        case authV2
        /// Мобильная зона v10: refresh, push, чаты, ЕСИА, мультиаккаунт (подтверждено).
        case mobile
        /// Дневниковая группа: база не найдена живой пробой без сессии,
        /// приходит в targets-конфиге. По умолчанию mobile-зона.
        case diary

        var baseURL: URL {
            switch self {
            case .authV2:
                return URL(string: "https://api.dnevnik.ru/v2")!
            case .mobile, .diary:
                // Единая база мобильной зоны; diary — до mitmproxy считаем той же,
                // отдельная константа для быстрой правки по итогам сессии.
                return URL(string: "https://api.dnevnik.ru/mobile/v10")!
            }
        }
    }

    enum APIError: Error, LocalizedError {
        case badStatus(Int, Data)
        case noToken

        var errorDescription: String? {
            switch self {
            case let .badStatus(code, body):
                let snippet = String(data: body.prefix(300), encoding: .utf8) ?? ""
                return "HTTP \(code) \(snippet)"
            case .noToken:
                return "Нет токена авторизации"
            }
        }
    }

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Выполняет запрос к зоне API. При 401 пробует обновить токен один раз.
    func request(area: Area = .mobile,
                 path: String,
                 method: String = "GET",
                 query: [URLQueryItem] = [],
                 body: Data? = nil,
                 headers: [String: String] = [:],
                 authorized: Bool = true,
                 retriedAfterRefresh: Bool = false) async throws -> Data {
        var response = try await rawRequest(area: area, path: path, method: method, query: query,
                                            body: body, headers: headers, authorized: authorized)

        if response.status == 401, authorized, !retriedAfterRefresh,
           KeychainStore.shared.get(SecureKeys.refreshToken) != nil {
            if try await AuthService.refreshTokens() {
                response = try await rawRequest(area: area, path: path, method: method, query: query,
                                                body: body, headers: headers, authorized: authorized)
            }
        }

        guard (200..<300).contains(response.status) else {
            throw APIError.badStatus(response.status, response.data)
        }
        return response.data
    }

    private func rawRequest(area: Area,
                            path: String,
                            method: String,
                            query: [URLQueryItem],
                            body: Data?,
                            headers: [String: String],
                            authorized: Bool) async throws -> (status: Int, data: Data) {
        var components = URLComponents(url: area.baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }

        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(Self.appVersion, forHTTPHeaderField: "appVersion")
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }

        if authorized {
            guard let token = KeychainStore.shared.get(SecureKeys.accessToken) else {
                throw APIError.noToken
            }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue(token, forHTTPHeaderField: "accessToken")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            return (-1, data)
        }
        return (http.statusCode, data)
    }

    /// POST/PUT JSON-хелпер.
    func jsonRequest(area: Area = .mobile,
                     path: String,
                     method: String = "POST",
                     json: Encodable,
                     headers: [String: String] = [:],
                     authorized: Bool = true) async throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let body = try encoder.encode(AnyEncodable(json))
        return try await request(area: area, path: path, method: method, body: body, headers: [
            "Content-Type": "application/json",
        ], authorized: authorized)
    }
}

/// Стирание типов для jsonRequest.
struct AnyEncodable: Encodable {
    private let encodeFunc: (Encoder) throws -> Void

    init(_ wrapped: Encodable) {
        encodeFunc = wrapped.encode
    }

    func encode(to encoder: Encoder) throws {
        try encodeFunc(encoder)
    }
}
