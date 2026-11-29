import Foundation
import Security

/// Ошибки сокета.
enum XMPPSocketError: LocalizedError {
    case dnsFailed
    case connectFailed(errnoValue: Int32)
    case tlsHandshakeFailed(OSStatus)
    case notConnected
    case closed

    var errorDescription: String? {
        switch self {
        case .dnsFailed: return "Не удалось разрешить адрес XMPP-сервера"
        case let .connectFailed(code): return "Не удалось подключиться к XMPP-серверу (errno \(code))"
        case let .tlsHandshakeFailed(status): return "TLS-рукопожатие XMPP не удалось (OSStatus \(status))"
        case .notConnected: return "Соединение с XMPP не установлено"
        case .closed: return "Соединение закрыто"
        }
    }
}

/// TCP-сокет с ручным STARTTLS-апгрейдом через Security.framework.
/// Network.framework не умеет повышать TLS в установленном соединении,
/// а сервер Дневника (VERIFIED: xmpp.dnevnik.ru:5222) отвечает только
/// plaintext + STARTTLS. Сертификат валидируется по цепочке и имени хоста
/// (политика SSLContext по умолчанию, SSLSetPeerDomainName).
final class XMPPSocket {
    private var fd: Int32 = -1
    private var tlsContext: SSLContext?
    private var isConnected = false

    var isTLS: Bool { tlsContext != nil }

    /// TCP-подключение к host:port.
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
            let socketFd = socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
            if socketFd >= 0 {
                let connectResult = connect(socketFd, ai.pointee.ai_addr, ai.pointee.ai_addrlen)
                if connectResult == 0 {
                    fd = socketFd
                    isConnected = true
                    return
                }
                lastErrno = errno
                close(socketFd)
            }
            cursor = ai.pointee.ai_next
        }
        throw XMPPSocketError.connectFailed(errnoValue: lastErrno)
    }

    /// STARTTLS: рукопожатие поверх установленного TCP с проверкой сертификата.
    func startTLS(hostname: String) throws {
        guard isConnected, fd >= 0 else { throw XMPPSocketError.notConnected }

        guard let context = SSLCreateContext(nil, kSSLClientSide, kSSLStreamType) else {
            throw XMPPSocketError.tlsHandshakeFailed(errSSLInternal)
        }
        // Политика по умолчанию: проверка цепочки + совпадение имени хоста.
        SSLSetSessionOption(context, kSSLSessionOptionBreakOnServerAuth, 0)
        let status = SSLSetPeerDomainName(context, hostname, hostname.utf8.count)
        guard status == errSecSuccess else {
            throw XMPPSocketError.tlsHandshakeFailed(status)
        }
        SSLSetIOFuncs(context, xmppSocketRead, xmppSocketWrite)
        var fdRef = fd
        let setConnStatus = SSLSetConnection(context, &fdRef)
        guard setConnStatus == errSecSuccess else {
            throw XMPPSocketError.tlsHandshakeFailed(setConnStatus)
        }
        let handshakeStatus = SSLHandshake(context)
        guard handshakeStatus == errSecSuccess else {
            SSLContextDispose(context)
            closeSocket()
            throw XMPPSocketError.tlsHandshakeFailed(handshakeStatus)
        }
        tlsContext = context
    }

    /// Чтение до `maxBytes` (учитывает TLS-состояние).
    func read(maxBytes: Int = 16_384) throws -> Data {
        guard isConnected else { throw XMPPSocketError.notConnected }

        if let context = tlsContext {
            var buffer = [UInt8](repeating: 0, count: maxBytes)
            var processed = 0
            let status = SSLRead(context, &buffer, maxBytes, &processed)
            if status == errSSLClosedGraceful && processed == 0 {
                throw XMPPSocketError.closed
            }
            guard status == errSecSuccess, processed > 0 else {
                throw XMPPSocketError.closed
            }
            return Data(buffer[0..<processed])
        }

        var buffer = [UInt8](repeating: 0, count: maxBytes)
        let n = recv(fd, &buffer, maxBytes, 0)
        guard n > 0 else { throw XMPPSocketError.closed }
        return Data(buffer[0..<n])
    }

    func write(_ data: Data) throws {
        guard isConnected else { throw XMPPSocketError.notConnected }

        if let context = tlsContext {
            var buffer = [UInt8](data)
            try buffer.withUnsafeMutableBufferPointer { bp in
                var offset = 0
                while offset < bp.count {
                    var processed = 0
                    let status = SSLWrite(context, bp.baseAddress! + offset, bp.count - offset, &processed)
                    guard status == errSecSuccess else { throw XMPPSocketError.closed }
                    guard processed > 0 else { throw XMPPSocketError.closed }
                    offset += processed
                }
            }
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
        if let context = tlsContext {
            SSLContextDispose(context)
            tlsContext = nil
        }
        isConnected = false
    }

    deinit {
        closeSocket()
    }
}

/// IO-колбэки SSLContext (C-функции, работают с дескриптором сокета).
private func xmppSocketRead(_ connection: SSLConnectionRef, _ data: UnsafeMutableRawPointer?, _ dataLength: UnsafeMutablePointer<Int>) -> OSStatus {
    let fd = connection.assumingMemoryBound(to: Int32.self).pointee
    guard let buffer = data?.assumingMemoryBound(to: UInt8.self) else {
        return errSSLInternal
    }
    let wanted = dataLength.pointee
    var total = 0
    while total < wanted {
        let n = recv(fd, buffer + total, wanted - total, 0)
        if n > 0 {
            total += n
        } else if n == 0 {
            break
        } else {
            if errno == EINTR { continue }
            return errSSLClosedAbort
        }
    }
    dataLength.pointee = total
    return total == wanted ? noErr : errSSLClosedGraceful
}

private func xmppSocketWrite(_ connection: SSLConnectionRef, _ data: UnsafeRawPointer?, _ dataLength: UnsafeMutablePointer<Int>) -> OSStatus {
    let fd = connection.assumingMemoryBound(to: Int32.self).pointee
    guard let buffer = data?.assumingMemoryBound(to: UInt8.self) else {
        return errSSLInternal
    }
    let wanted = dataLength.pointee
    var total = 0
    while total < wanted {
        let n = send(fd, buffer + total, wanted - total, 0)
        if n > 0 {
            total += n
        } else if n < 0 && errno == EINTR {
            continue
        } else {
            return errSSLClosedAbort
        }
    }
    dataLength.pointee = total
    return noErr
}
