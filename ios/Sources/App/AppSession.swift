import SwiftUI

/// Состояние сессии пользователя: наличие токенов в Keychain определяет,
/// показывать ли вход или основной интерфейс. Мультиаккаунт — список профилей.
@MainActor
final class AppSession: ObservableObject {
    enum State {
        case loading
        case unauthorized
        case authorized
    }

    static let shared = AppSession()

    @Published private(set) var state: State = .loading
    @Published var activeProfileId: Int?

    private init() {
        restoreSession()
    }

    /// Восстановление сессии из Keychain при запуске.
    func restoreSession() {
        let hasToken = KeychainStore.shared.get(SecureKeys.accessToken) != nil
        state = hasToken ? .authorized : .unauthorized
    }

    /// Сохранение токенов после успешной авторизации.
    func storeTokens(access: String, refresh: String?, tokenType: String?) {
        try? KeychainStore.shared.set(access, for: SecureKeys.accessToken)
        if let refresh { try? KeychainStore.shared.set(refresh, for: SecureKeys.refreshToken) }
        if let tokenType { try? KeychainStore.shared.set(tokenType, for: SecureKeys.tokenType) }
        state = .authorized
        Task { await NotificationsService.shared.requestAuthorization() }
    }

    /// Выход: отзыв push-токена на сервере и полная очистка Keychain.
    func logout() async {
        await NotificationsService.shared.clearTokenFromBackend()
        KeychainStore.shared.removeAll()
        activeProfileId = nil
        state = .unauthorized
    }
}
