import Foundation

/// Ошибки сокета.
enum XMPPSocketError: LocalizedError {
    case dnsFailed
    case connectFailed(errnoValue: Int32)
    case notConnected
    case closed
    case tlsHandshakeFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .dnsFailed: return "Не удалось разрешить адрес XMPP-сервера"
        case let .connectFailed(code): return "Не удалось подключиться к XMPP-серверу (errno \(code))"
        case .notConnected: return "Соединение с XMPP не установлено"
        case .closed: return "Соединение закрыто"
        case let .tlsHandshakeFailed(status): return "TLS-рукопожатие XMPP не удалось (OSStatus \(status))"
        }
    }
}

/// XMPP-сокет: POSIX TCP + STARTTLS-апгрейд **на том же дескрипторе**
/// (протокольное требование: TLS-рукопожатие выполняется в существующем
/// TCP-соединении, новое подключение сервер трактовал бы как plaintext).
/// TLS — ObjC-шим `XMPPTLSShim` (Secure Transport недоступен из Swift в
/// новых SDK, но остаётся в ObjC). Валидация сертификата: цепочка + имя
/// хоста (SSLSetPeerDomainName), отключение не предусмотрено.
/// Внешний API синхронный (используется блокирующим read-потоком транспорта).
final class XMPPSocket {
    private let shim = XMPPTLSShim()
    private var fd: Int32 = -1
    private(set) var isTLS = false

    /// TCP-подключение к host:port (POSIX; fd сохраняется для STARTTLS).
    func connect(host: String, port: UInt16) throws {
        closeSocket()

        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM

        var info: UnsafeMutablePointer<addrinfo>?
        let dnsStatus = getaddrinfo(host, String(port), &hints, &info)
        guard dnsStatus == 0, let first = info else {
            throw XMPPSocketError.dnsFailed
        }
        defer { freeaddrinfo(info) }

        var lastErrno: Int32 = 0
        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let ai = cursor {
            let candidate = socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
            if candidate >= 0 {
                if Darwin.connect(candidate, ai.pointee.ai_addr, ai.pointee.ai_addrlen) == 0 {
                    fd = candidate
                    return
                }
                lastErrno = errno
                close(candidate)
            }
            cursor = ai.pointee.ai_next
        }
        throw XMPPSocketError.connectFailed(errnoValue: lastErrno)
    }

    /// STARTTLS: рукопожатие на **том же** fd (протокольная семантика).
    /// Хост для проверки сертификата — домен JID (виртуальный хост сервера).
    func startTLS(hostname: String) throws {
        guard fd >= 0 else { throw XMPPSocketError.notConnected }

        let status = shim.handshake(onSocket: fd, peerName: hostname)
        guard status == errSecSuccess else {
            closeSocket()
            throw XMPPSocketError.tlsHandshakeFailed(status)
        }
        isTLS = true
    }

    /// Блокирующее чтение (вызывается из read-потока транспорта).
    func read(maxBytes: Int = 16_384) throws -> Data {
        guard fd >= 0 else { throw XMPPSocketError.notConnected }

        if isTLS {
            var buffer = [UInt8](repeating: 0, count: maxBytes)
            var length: Int32 = Int32(maxBytes)
            let status = shim.read(&buffer, length: &length)
            guard status == errSecSuccess, length > 0 else { throw XMPPSocketError.closed }
            return Data(buffer[0..<Int(length)])
        }

        var buffer = [UInt8](repeating: 0, count: maxBytes)
        let n = recv(fd, &buffer, maxBytes, 0)
        guard n > 0 else { throw XMPPSocketError.closed }
        return Data(buffer[0..<n])
    }

    /// Блокирующая запись.
    func write(_ data: Data) throws {
        guard fd >= 0 else { throw XMPPSocketError.notConnected }

        if isTLS {
            let status = data.withUnsafeBytes { raw -> OSStatus in
                guard let base = raw.baseAddress else { return errSSLInternal }
                return shim.write(base, length: Int32(data.count))
            }
            guard status == errSecSuccess else { throw XMPPSocketError.closed }
            return
        }

        let sent = data.withUnsafeBytes { raw in
            send(fd, raw.baseAddress, raw.count, 0)
        }
        guard sent == data.count else { throw XMPPSocketError.closed }
    }

    func closeSocket() {
        if fd >= 0 {
            close(fd)
            fd = -1
        }
        shim.dispose()
        isTLS = false
    }

    deinit {
        closeSocket()
    }
}
