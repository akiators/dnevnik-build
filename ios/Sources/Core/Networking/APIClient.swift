import Foundation

/// Клиент API Дневник.ру. Только URLSession, без сторонних библиотек.
/// Базовый адрес — `api.dnevnik.ru` (домен из entitlements оригинала; оригинал
/// доставляет его через targets-конфиг и кэширует в shared keychain).
/// Общие заголовки как в оригинале: `appVersion` + `accessToken` (Bearer).
/// Токены не логируются. Аналитических запросов клиент не выполняет.
final class APIClient {
    static let shared = APIClient()

    static let apiBase = URL(string: "https://api.dnevnik.ru")!
    static let appVersion = "10.5.8"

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

    /// Выполняет запрос. При 401 пробует обновить токен один раз и повторить.
    func request(path: String,
                 method: String = "GET",
                 query: [URLQueryItem] = [],
                 body: Data? = nil,
                 headers: [String: String] = [:],
                 authorized: Bool = true,
                 retriedAfterRefresh: Bool = false) async throws -> Data {
        var response = try await rawRequest(path: path, method: method, query: query,
                                            body: body, headers: headers, authorized: authorized)

        if response.status == 401, authorized, !retriedAfterRefresh,
           KeychainStore.shared.get(SecureKeys.refreshToken) != nil {
            if try await AuthService.refreshTokens() {
                response = try await rawRequest(path: path, method: method, query: query,
                                                body: body, headers: headers, authorized: authorized)
            }
        }

        guard (200..<300).contains(response.status) else {
            throw APIError.badStatus(response.status, response.data)
        }
        return response.data
    }

    private func rawRequest(path: String,
                            method: String,
                            query: [URLQueryItem],
                            body: Data?,
                            headers: [String: String],
                            authorized: Bool) async throws -> (status: Int, data: Data) {
        var components = URLComponents(url: Self.apiBase.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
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
    func jsonRequest(path: String,
                     method: String = "POST",
                     json: Encodable,
                     headers: [String: String] = [:],
                     authorized: Bool = true) async throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let body = try encoder.encode(AnyEncodable(json))
        return try await request(path: path, method: method, body: body, headers: [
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
