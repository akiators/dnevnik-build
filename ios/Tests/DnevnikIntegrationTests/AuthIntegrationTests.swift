import XCTest
@testable import DnevnikPrivate

/// Интеграционные тесты против живого сервера Дневник.ру.
/// Запускаются ТОЛЬКО в integration job (workflow_dispatch + environment
/// test-account). Без секретов каждый тест делает XCTSkip — это не успех и не
/// падение, а честная фиксация «проверка требует аккаунта».
///
/// Правила безопасности: секреты читаются из переменных окружения
/// DNEVNIK_TEST_LOGIN / DNEVNIK_TEST_PASSWORD; не выводятся в логи и не
/// попадают в сообщения ошибок.
final class AuthIntegrationTests: XCTestCase {

    private func requireCredentials() throws -> (login: String, password: String) {
        let login = ProcessInfo.processInfo.environment["DNEVNIK_TEST_LOGIN"] ?? ""
        let password = ProcessInfo.processInfo.environment["DNEVNIK_TEST_PASSWORD"] ?? ""
        guard !login.isEmpty, !password.isEmpty else {
            throw XCTSkip("Секреты test-account не настроены — интеграционная проверка требует аккаунта")
        }
        return (login, password)
    }

    /// VERIFIED-цель: контракт входа с реальными реквизитами.
    /// Ожидание: 200 + пара токенов (после живой пробы мы знаем только 403-ветку).
    func testLoginWithRealCredentials() async throws {
        let creds = try requireCredentials()
        do {
            try await AuthService.login(username: creds.login, password: creds.password)
            let access = KeychainStore.shared.get(SecureKeys.accessToken)
            XCTAssertFalse(access?.isEmpty ?? true, "accessToken должен быть сохранён в Keychain")
        } catch {
            // Не включаем пароль/токены в сообщение.
            XCTFail("Вход с тестовыми реквизитами не удался: \(error.localizedDescription)")
        }
    }

    /// Неверный пароль → 403 authorizationFailed (ветка подтверждена живой пробой).
    func testLoginWithWrongPassword() async throws {
        let creds = try requireCredentials()
        do {
            try await AuthService.login(username: creds.login, password: "\(creds.password)!")
            XCTFail("ожидался отказ авторизации")
        } catch let error as APIClient.APIError {
            guard case let .badStatus(code, body) = error else { return XCTFail("неожиданный тип ошибки") }
            XCTAssertEqual(code, 403)
            let bodyText = String(data: body, encoding: .utf8) ?? ""
            XCTAssertTrue(bodyText.contains("authorizationFailed"), "ожидался тип authorizationFailed")
        } catch {
            XCTFail("неожиданная ошибка: \(error.localizedDescription)")
        }
    }

    /// Обновление токена реальным refreshToken (после успешного входа).
    func testTokenRefresh() async throws {
        let creds = try requireCredentials()
        try await AuthService.login(username: creds.login, password: creds.password)
        guard let refresh = KeychainStore.shared.get(SecureKeys.refreshToken) else {
            return XCTFail("сервер не вернул refreshToken — сверить контракты ответа")
        }
        let ok = try await AuthService.refreshTokens()
        XCTAssertTrue(ok, "refresh реальным токеном не удался")
        let newAccess = KeychainStore.shared.get(SecureKeys.accessToken)
        XCTAssertFalse(newAccess?.isEmpty ?? true)
    }

    /// VERIFIED-цель: публичный список регионов ЕСИА (без аккаунта).
    func testEsiaRegionsLive() async throws {
        let regions = try await AuthService.esiaRegions()
        XCTAssertFalse(regions.isEmpty, "сервер вернул пустой список регионов")
        XCTAssertTrue(regions.allSatisfy { $0.regionId > 0 })
    }

    /// Мультиаккаунт: маршрут VERIFIED (401 без токена); с токеном ждём 200.
    func testLinkedUsersWithToken() async throws {
        let creds = try requireCredentials()
        try await AuthService.login(username: creds.login, password: creds.password)
        let data = try await AuthService.linkedUsers()
        XCTAssertFalse(data.isEmpty)
        // Структура не asserts'им — фиксируем факт 200 с непустым телом.
    }

    /// Очистка тестовой сессии после каждого теста.
    override func tearDown() {
        KeychainStore.shared.removeAll()
        super.tearDown()
    }
}
