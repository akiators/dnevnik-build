import Foundation
import Network

/// XMPP-транспорт мессенджера Дневника на Network.framework.
/// Без сторонних библиотек: SASL PLAIN, открытие stream, bind, XEP-0199 ping,
/// приём/отправка message-стanza, авто-reconnect с backoff.
///
/// Особенности: корневой `<stream:stream>` никогда не закрывается в буфере —
/// при разборе он исключается из подсчёта глубины. TLS используется прямой
/// (implicit); если сервер требует STARTTLS — правка в `connect()`.
///
/// Токены, JID, пароль и тексты сообщений не логируются.
final class ChatTransportService {
    private let config: ChatConfig
    private let queue = DispatchQueue(label: "ru.dnevnikprivate.chat.transport")

    private var connection: NWConnection?
    private var session: ResolvedChatSession?
    private var buffer = Data()
    private var pingTimer: DispatchSourceTimer?
    private var reconnectAttempt = 0
    private var isStopped = false
    private var boundJID: String?
    private var isAuthenticated = false

    private var eventContinuation: AsyncStream<ChatEvent>.Continuation?

    /// Поток событий транспорта (подключение, сообщения, разрывы).
    var events: AsyncStream<ChatEvent> {
        AsyncStream { continuation in
            self.eventContinuation = continuation
        }
    }

    init(config: ChatConfig = ChatConfig()) {
        self.config = config
    }

    // MARK: - Публичный API

    /// Загружает креды из `/chat/credentials` и устанавливает соединение.
    func start() async throws {
        let data = try await APIClient.shared.request(path: "chat/credentials")
        let decoder = JSONDecoder()
        guard let credentials = try? decoder.decode(XMPPCredentials.self, from: data),
              let jid = credentials.resolvedJid,
              let password = credentials.password else {
            throw ChatTransportError.credentialsMissing
        }

        // Хост берём из ответа; если его нет — из ChatConfig (первый прогон определит).
        let host = credentials.resolvedHost ?? config.host
        guard !host.isEmpty else {
            throw ChatTransportError.hostNotConfigured
        }

        let resolved = ResolvedChatSession(
            jid: jid,
            password: password,
            host: host,
            port: UInt16(credentials.port ?? Int(config.port))
        )
        session = resolved
        isStopped = false
        reconnectAttempt = 0
        connect(resolved)
    }

    func stop() {
        isStopped = true
        queue.async { [weak self] in
            self?.teardown(keepEvents: false)
        }
    }

    /// Отправка сообщения.
    func send(to jid: String, body: String) async throws {
        let outgoingID = UUID().uuidString
        let stanza = "<message type='chat' id='\(outgoingID)' to='\(Self.escapeXML(jid))'>"
            + "<body>\(Self.escapeXML(body))</body></message>"
        try await sendRaw(stanza)

        eventContinuation?.yield(.message(ChatMessage(
            id: outgoingID,
            from: boundJID ?? session?.jid ?? "",
            to: jid,
            body: body,
            timestamp: Date(),
            isOutgoing: true
        )))
    }

    // MARK: - Соединение

    private func connect(_ session: ResolvedChatSession) {
        queue.async { [weak self] in
            guard let self, !self.isStopped else { return }
            self.teardown(keepEvents: true)
            self.isAuthenticated = false

            let tlsOptions = NWProtocolTLS.Options()
            let tcpOptions = NWProtocolTCP.Options()
            let parameters = NWParameters(tls: tlsOptions, tcp: tcpOptions)
            let connection = NWConnection(
                host: NWEndpoint.Host(session.host),
                port: NWEndpoint.Port(rawValue: session.port) ?? 5222,
                using: parameters
            )
            self.connection = connection
            connection.stateUpdateHandler = { [weak self] state in
                self?.queue.async {
                    switch state {
                    case .ready:
                        self?.openStream()
                    case let .failed(error):
                        self?.scheduleReconnect(error)
                    default:
                        break
                    }
                }
            }
            connection.start(queue: self.queue)
            self.receiveLoop()
        }
    }

    private func openStream() {
        guard let session else { return }
        let domain = session.jid.split(separator: "@").last.map(String.init) ?? session.host
        sendRawNoWait("<stream:stream xmlns='jabber:client' "
            + "xmlns:stream='http://etherx.jabber.org/streams' "
            + "to='\(Self.escapeXML(domain))' version='1.0'>")

        // SASL PLAIN: base64(\0authcid\0password)
        let plain = "\u{0}\(session.jid)\u{0}\(session.password)"
        let encoded = Data(plain.utf8).base64EncodedString()
        sendRawNoWait("<auth xmlns='urn:ietf:params:xml:ns:xmpp-sasl' mechanism='PLAIN'>\(encoded)</auth>")
    }

    /// Повторное открытие потока после аутентификации + bind ресурса.
    private func restartStreamAndBind() {
        guard let session else { return }
        let domain = session.jid.split(separator: "@").last.map(String.init) ?? session.host
        sendRawNoWait("<stream:stream xmlns='jabber:client' "
            + "xmlns:stream='http://etherx.jabber.org/streams' "
            + "to='\(Self.escapeXML(domain))' version='1.0'>")
        sendRawNoWait("<iq type='set' id='bind1'><bind xmlns='urn:ietf:params:xml:ns:xmpp-bind'/></iq>")
        sendRawNoWait("<presence/>")
        isAuthenticated = true
        reconnectAttempt = 0
        startPing()
        eventContinuation?.yield(.connected)
    }

    private func startPing() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + config.pingInterval, repeating: config.pingInterval)
        timer.setEventHandler { [weak self] in
            let id = UUID().uuidString
            self?.sendRawNoWait("<iq type='get' id='\(id)'><ping xmlns='urn:xmpp:ping'/></iq>")
        }
        timer.resume()
        pingTimer = timer
    }

    private func receiveLoop() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            self.queue.async {
                if let data, !data.isEmpty {
                    self.buffer.append(data)
                    self.processBuffer()
                }
                if let error {
                    self.scheduleReconnect(error)
                    return
                }
                if isComplete {
                    self.scheduleReconnect(nil)
                    return
                }
                self.receiveLoop()
            }
        }
    }

    // MARK: - Разбор потока

    /// Разделяет буфер на завершённые top-level элементы.
    private func processBuffer() {
        guard let chunk = String(data: buffer, encoding: .utf8) else {
            buffer.removeAll()
            return
        }

        var depth = 0
        var topStart: String.Index?
        var i = chunk.startIndex
        var processedUpTo = chunk.startIndex

        while i < chunk.endIndex {
            if chunk[i] != "<" {
                i = chunk.index(after: i)
                continue
            }
            guard let tagEnd = tagEndIndex(from: i, in: chunk) else {
                break // незавершённый тег — ждём данных
            }
            let tag = String(chunk[i...tagEnd])

            if tag.hasPrefix("</") {
                depth -= 1
                if depth == 0, let start = topStart {
                    handleStanza(String(chunk[start...tagEnd]))
                    topStart = nil
                    processedUpTo = chunk.index(after: tagEnd)
                }
            } else if tag.hasPrefix("<stream:stream") || tag.hasPrefix("<stream ") {
                // Корневой заголовок потока: из глубины исключён (не закрывается).
            } else if tag.hasPrefix("</stream") {
                // Закрытие потока — игнорируем.
            } else if tag.hasPrefix("<!") || tag.hasPrefix("<?") {
                // Объявления — пропускаем.
            } else if tag.hasSuffix("/>") {
                // Self-closing элемент: если на верхнем уровне — это готовая stanza.
                if depth == 0 {
                    handleStanza(tag)
                    processedUpTo = chunk.index(after: tagEnd)
                }
            } else {
                if depth == 0 { topStart = i }
                depth += 1
            }
            i = chunk.index(after: tagEnd)
        }

        buffer = Data(String(chunk[processedUpTo...]).utf8)
    }

    /// Конец тега с учётом кавычек внутри атрибутов.
    private func tagEndIndex(from start: String.Index, in chunk: String) -> String.Index? {
        var i = chunk.index(after: start)
        var quote: Character?
        while i < chunk.endIndex {
            let char = chunk[i]
            if let openQuote = quote {
                if char == openQuote { quote = nil }
            } else if char == "'" || char == "\"" {
                quote = char
            } else if char == ">" {
                return i
            }
            i = chunk.index(after: i)
        }
        return nil
    }

    private func handleStanza(_ stanza: String) {
        // SASL
        if stanza.contains("urn:ietf:params:xml:ns:xmpp-sasl") {
            if stanza.contains("<success") {
                restartStreamAndBind()
            } else if stanza.contains("<failure") {
                eventContinuation?.yield(.disconnected(ChatTransportError.authFailed("SASL failure")))
            }
            return
        }

        // Bind-ответ — фиксируем полный JID.
        if stanza.contains("xmpp-bind"),
           let jidStart = stanza.range(of: "<jid>"),
           let jidEnd = stanza.range(of: "</jid>") {
            boundJID = String(stanza[jidStart.upperBound..<jidEnd.lowerBound])
        }

        // Сообщения.
        guard stanza.hasPrefix("<message"),
              let bodyStart = stanza.range(of: "<body>") else { return }
        let bodyEnd = stanza.range(of: "</body>")
        let raw = String(stanza[bodyStart.upperBound..<(bodyEnd?.lowerBound ?? stanza.endIndex)])
        let body = Self.unescapeXML(raw)

        let from = Self.attribute("from", in: stanza) ?? ""
        let to = Self.attribute("to", in: stanza) ?? ""
        let id = Self.attribute("id", in: stanza) ?? UUID().uuidString

        eventContinuation?.yield(.message(ChatMessage(
            id: id, from: from, to: to, body: body, timestamp: Date(), isOutgoing: false
        )))
    }

    // MARK: - Отправка/разрыв

    private func sendRawNoWait(_ string: String) {
        connection?.send(content: Data(string.utf8), completion: .contentProcessed { _ in })
    }

    private func sendRaw(_ string: String) async throws {
        guard let connection else {
            throw ChatTransportError.notConnected
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: Data(string.utf8), completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }

    private func scheduleReconnect(_ error: Error?) {
        guard !isStopped else { return }
        if isAuthenticated {
            eventContinuation?.yield(.disconnected(error))
        }
        teardown(keepEvents: true)

        let delays = config.reconnectBackoff
        let delay = delays[min(reconnectAttempt, delays.count - 1)]
        reconnectAttempt += 1

        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.isStopped, let session = self.session else { return }
            self.connect(session)
        }
    }

    private func teardown(keepEvents: Bool) {
        pingTimer?.cancel()
        pingTimer = nil
        connection?.cancel()
        connection = nil
        buffer.removeAll()
        boundJID = nil
        if !keepEvents {
            eventContinuation?.finish()
        }
    }

    // MARK: - XML-хелперы

    private static func escapeXML(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "'", with: "&apos;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func unescapeXML(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func attribute(_ name: String, in stanza: String) -> String? {
        for quote in ["'", "\""] {
            let pattern = "\(name)=\(quote)"
            if let start = stanza.range(of: pattern) {
                let afterQuote = stanza.index(start.upperBound, offsetBy: 0)
                if let end = stanza[afterQuote...].firstIndex(of: Character(quote)) {
                    return String(stanza[afterQuote..<end])
                }
            }
        }
        return nil
    }
}
