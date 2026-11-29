import Foundation

/// Конфигурация XMPP-транспорта мессенджера Дневника.
/// Хост XMPP в бинарнике оригинала отсутствует — оригинал получает JID и,
/// предположительно, сервер из ответа `/chat/credentials`. Значения вынесены
/// сюда: уточняются одной правкой после первой mitmproxy-сверки.
struct ChatConfig {
    /// XMPP-хост (реконструкция: обычно jabber-поддомен домена API).
    var host: String = ""
    /// Стандартный XMPP-порт с TLS.
    var port: UInt16 = 5222
    /// Интервал XEP-0199 keepalive.
    var pingInterval: TimeInterval = 30
    /// Задержки реконнекта.
    var reconnectBackoff: [TimeInterval] = [5, 15, 60]
}

/// Ответ `/chat/credentials`: учётные данные XMPP (реконструкция полей,
/// все опциональны — реальные имена сверяются при первом прогоне).
struct XMPPCredentials: Codable {
    let jid: String?
    let jabberJid: String?
    let password: String?
    let server: String?
    let host: String?
    let port: Int?

    /// JID в независимости от имени поля.
    var resolvedJid: String? { jid ?? jabberJid }
    var resolvedHost: String? { host ?? server }
}

/// Загруженные креды XMPP после заполнения конфига.
struct ResolvedChatSession {
    let jid: String
    let password: String
    let host: String
    let port: UInt16
}

/// Сообщение чата.
struct ChatMessage: Identifiable, Equatable {
    let id: String
    let from: String
    let to: String
    let body: String
    let timestamp: Date
    let isOutgoing: Bool
}

/// События транспорта для UI.
enum ChatEvent {
    case connected
    case disconnected(Error?)
    case message(ChatMessage)
}

enum ChatTransportError: LocalizedError {
    case hostNotConfigured
    case credentialsMissing
    case notConnected
    case authFailed(String)

        var errorDescription: String? {
        switch self {
        case .hostNotConfigured:
            return "XMPP-хост не сконфигурирован (см. ChatConfig) — требуется сверка контракта /chat/credentials"
        case .credentialsMissing:
            return "Не получены креды XMPP (/chat/credentials)"
        case .notConnected:
            return "XMPP-соединение не установлено"
        case let .authFailed(reason):
            return "XMPP-аутентификация отклонена: \(reason)"
        }
    }
}
