import Foundation

/// Конфигурация XMPP-транспорта мессенджера Дневника.
/// Хост VERIFIED живой пробой: `xmpp.dnevnik.ru:5222` — настоящий XMPP-сервер
/// (отвечает stream-заголовком, `host-unknown` на неверный виртуальный хост,
/// plaintext + STARTTLS; direct-TLS на 5222 отклоняется WRONG_VERSION_NUMBER).
/// Виртуальный хост (домен JID) приходит из ответа `/chat/credentials`.
struct ChatConfig {
    /// XMPP-хост (VERIFIED живой пробой).
    var host: String = "xmpp.dnevnik.ru"
    /// Стандартный XMPP-порт (plaintext, TLS включается через STARTTLS).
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
    /// Домен виртуального хоста (часть JID после @) — параметр `to` stream-заголовка.
    let domain: String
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

/// Состояния протокола. `connected` выставляется только после
/// успешного resource binding (требование корректного XMPP-стейт-машины).
enum XMPPState: Equatable {
    case idle
    case tcpConnected
    case starttlsRequested
    case tlsEstablished
    case saslRequested
    case saslSuccess
    case bindRequested
    case connected
}

enum ChatTransportError: LocalizedError {
    case credentialsMissing
    case notConnected
    case authFailed(String)
    case protocolViolation(String)

    var errorDescription: String? {
        switch self {
        case .credentialsMissing:
            return "Не получены креды XMPP (/chat/credentials)"
        case .notConnected:
            return "XMPP-соединение не установлено"
        case let .authFailed(reason):
            return "XMPP-аутентификация отклонена: \(reason)"
        case let .protocolViolation(step):
            return "Нарушение протокола XMPP на этапе: \(step)"
        }
    }
}
