import Foundation

/// XMPP-транспорт мессенджера Дневника — полный протокол поверх XMPPSocket.
///
/// Поток протокола (все шаги обязательны, `.connected` только после bind):
/// 1. TCP к `xmpp.dnevnik.ru:5222` (VERIFIED живой пробой: сервер отвечает
///    stream-заголовком; direct-TLS на 5222 отклоняется — включается STARTTLS).
/// 2. Stream-заголовок с `to` = домен JID (из POST `/chat/credentials`).
/// 3. stream:features → если `<starttls/>` — отправка starttls → `<proceed/>`
///    → TLS-апгрейд с проверкой сертификата (chain + hostname) → новый stream.
/// 4. SASL PLAIN → `<success/>` → рестарт потока.
/// 5. stream:features → resource binding (iq set, xmpp-bind) → результат с
///    полным JID → presence → **connected**.
/// 6. Сессия: message, XEP-0199 ping (+ pong на серверный ping),
///    XEP-0030 disco#info ответ, auto-reconnect backoff 5/15/60.
///
/// Разборstanza устойчив к разрыву XML по TCP-пакетам (буфер + глубина тегов,
/// корневой stream:stream исключён из подсчёта). JID/пароль/тексты не логируются.
final class ChatTransportService {
    private let config: ChatConfig
    private let socket = XMPPSocket()
    private let queue = DispatchQueue(label: "ru.dnevnikprivate.chat.transport")

    private var session: ResolvedChatSession?
    private var buffer = Data()
    private var pingTimer: DispatchSourceTimer?
    private var reconnectAttempt = 0
    private var isStopped = false
    private var boundJID: String?
    private(set) var state: XMPPState = .idle

    private var eventContinuation: AsyncStream<ChatEvent>.Continuation?

    /// Поток событий транспорта (`.connected` только после успешного bind).
    var events: AsyncStream<ChatEvent> {
        AsyncStream { continuation in
            self.eventContinuation = continuation
        }
    }

    init(config: ChatConfig = ChatConfig()) {
        self.config = config
    }

    // MARK: - Публичный API

    /// Загружает креды POST `/chat/credentials` (VERIFIED: GET возвращает 405)
    /// и запускает полный протокол подключения.
    func start() async throws {
        let data = try await APIClient.shared.request(
            area: .mobile,
            path: "chat/credentials",
            method: "POST",
            body: Data("{}".utf8),
            headers: ["Content-Type": "application/json"]
        )
        let credentials = try? JSONDecoder().decode(XMPPCredentials.self, from: data)
        guard let credentials, let jid = credentials.resolvedJid,
              let password = credentials.password else {
            throw ChatTransportError.credentialsMissing
        }

        let host = credentials.resolvedHost ?? config.host
        let domain = jid.split(separator: "@").last.map(String.init) ?? host
        let resolved = ResolvedChatSession(
            jid: jid,
            password: password,
            host: host,
            port: UInt16(credentials.port ?? Int(config.port)),
            domain: domain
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

    /// Отправка сообщения (только в состоянии connected).
    func send(to jid: String, body: String) async throws {
        guard state == .connected else { throw ChatTransportError.notConnected }
        let outgoingID = UUID().uuidString
        let stanza = "<message type='chat' id='\(outgoingID)' to='\(XMPPXML.escape(jid))'>"
            + "<body>\(XMPPXML.escape(body))</body></message>"
        try socket.write(Data(stanza.utf8))

        eventContinuation?.yield(.message(ChatMessage(
            id: outgoingID,
            from: boundJID ?? session?.jid ?? "",
            to: jid,
            body: body,
            timestamp: Date(),
            isOutgoing: true
        )))
    }

    // MARK: - Протокол

    private func connect(_ session: ResolvedChatSession) {
        queue.async { [weak self] in
            guard let self, !self.isStopped else { return }
            self.teardown(keepEvents: true)
            do {
                try self.socket.connect(host: session.host, port: session.port)
                self.state = .tcpConnected
                // Шаг 2: stream в plaintext — сервер предложит STARTTLS в features.
                self.sendStreamHeader(domain: session.domain)
                self.startReadLoop()
            } catch {
                self.scheduleReconnect(error)
            }
        }
    }

    private func sendStreamHeader(domain: String) {
        let header = "<stream:stream xmlns='jabber:client' "
            + "xmlns:stream='http://etherx.jabber.org/streams' "
            + "to='\(XMPPXML.escape(domain))' version='1.0'>"
        try? socket.write(Data(header.utf8))
    }

    /// Блокирующее чтение в отдельном потоке; разборstanza — в serial-очереди.
    private func startReadLoop() {
        let thread = Thread { [weak self] in
            guard let self else { return }
            while !self.isStopped {
                do {
                    let data = try self.socket.read()
                    self.queue.async {
                        self.buffer.append(data)
                        self.processBuffer()
                    }
                } catch {
                    guard !self.isStopped else { return }
                    self.queue.async {
                        self.scheduleReconnect(error)
                    }
                    return
                }
            }
        }
        thread.name = "xmpp-read"
        thread.start()
    }

    /// Разбор буфера на завершённые top-level элементы. Устойчив к разрыву
    /// XML между TCP-пакетами: буфер копится, обрабатываются только
    /// полностью закрытыеstanza.
    /// Разбор буфера: закрытыеstanza через XMPPXML.split (устойчив к разрывам TCP).
    private func processBuffer() {
        guard let chunk = String(data: buffer, encoding: .utf8) else {
            buffer.removeAll()
            return
        }
        let result = XMPPXML.split(chunk)
        for stanza in result.stanzas {
            handleStanza(stanza)
        }
        buffer = Data(result.remainder.utf8)
    }

    // MARK: - Стейт-машина протокола

    private func handleStanza(_ stanza: String) {
        switch state {
        case .tcpConnected, .tlsEstablished:
            handleFeatures(stanza)
        case .starttlsRequested:
            handleStarttlsProceed(stanza)
        case .saslRequested:
            handleSaslResult(stanza)
        case .bindRequested:
            handleBindResult(stanza)
        case .connected:
            handleSessionStanza(stanza)
        case .idle, .saslSuccess:
            break
        }
    }

    private func handleFeatures(_ stanza: String) {
        guard stanza.contains("stream:features") else {
            if stanza.contains("<error") {
                let reason = XMPPXML.attribute("type", in: stanza) ?? "stream error"
                scheduleReconnect(ChatTransportError.protocolViolation(reason))
            }
            return
        }

        // Шаг 3: STARTTLS.
        if !socket.isTLS && stanza.contains("starttls") {
            state = .starttlsRequested
            write("<starttls xmlns='urn:ietf:params:xml:ns:xmpp-tls'/>")
            return
        }

        // Шаг 4: SASL PLAIN.
        if state != .saslSuccess && stanza.contains("mechanisms") && stanza.contains("PLAIN") {
            guard let session else { return }
            let plain = "\u{0}\(session.jid)\u{0}\(session.password)"
            let encoded = Data(plain.utf8).base64EncodedString()
            state = .saslRequested
            write("<auth xmlns='urn:ietf:params:xml:ns:xmpp-sasl' mechanism='PLAIN'>\(encoded)</auth>")
            return
        }

        // Шаг 5: bind — features после успешной SASL содержат xmpp-bind.
        if state == .saslSuccess && stanza.contains("urn:ietf:params:xml:ns:xmpp-bind") {
            state = .bindRequested
            write("<iq type='set' id='bind1'><bind xmlns='urn:ietf:params:xml:ns:xmpp-bind'/></iq>")
        }
    }

    private func handleStarttlsProceed(_ stanza: String) {
        guard let session else { return }
        if stanza.contains("<proceed") {
            do {
                try socket.startTLS(hostname: session.domain)
                state = .tlsEstablished
                sendStreamHeader(domain: session.domain)
            } catch {
                scheduleReconnect(error)
            }
        } else if stanza.contains("<failure") {
            scheduleReconnect(ChatTransportError.protocolViolation("STARTTLS failure"))
        }
    }

    private func handleSaslResult(_ stanza: String) {
        guard let session else { return }
        if stanza.contains("<success") {
            state = .saslSuccess
            sendStreamHeader(domain: session.domain) // рестарт потока после SASL
        } else if stanza.contains("<failure") {
            let failure = ChatTransportError.authFailed("SASL failure")
            eventContinuation?.yield(.disconnected(failure))
            scheduleReconnect(failure)
        }
    }

    private func handleBindResult(_ stanza: String) {
        guard stanza.hasPrefix("<iq") else {
            scheduleReconnect(ChatTransportError.protocolViolation("ожидался iq-ответ bind"))
            return
        }
        if stanza.contains("type='result'") || stanza.contains("type=\"result\"") {
            if let jidStart = stanza.range(of: "<jid>"),
               let jidEnd = stanza.range(of: "</jid>") {
                boundJID = String(stanza[jidStart.upperBound..<jidEnd.lowerBound])
            }
            write("<presence/>")
            state = .connected
            reconnectAttempt = 0
            startPing()
            eventContinuation?.yield(.connected)
        } else if stanza.contains("type='error'") || stanza.contains("type=\"error\"") {
            scheduleReconnect(ChatTransportError.protocolViolation("bind error"))
        }
    }

    /// Подключённая фаза: сообщения, пинг, disco.
    private func handleSessionStanza(_ stanza: String) {
        // XEP-0199: серверный ping → pong.
        if stanza.contains("urn:xmpp:ping"),
           stanza.contains("type='get'") || stanza.contains("type=\"get\"") {
            let id = XMPPXML.attribute("id", in: stanza) ?? ""
            let from = XMPPXML.attribute("from", in: stanza) ?? ""
            let to = from.isEmpty ? "" : " to='\(XMPPXML.escape(from))'"
            write("<iq type='result' id='\(id)'\(to)/>")
            return
        }

        // XEP-0030: disco#info → ответ клиента.
        if stanza.contains("disco#info"),
           stanza.contains("type='get'") || stanza.contains("type=\"get\"") {
            let id = XMPPXML.attribute("id", in: stanza) ?? ""
            let from = XMPPXML.attribute("from", in: stanza) ?? ""
            let to = from.isEmpty ? "" : " to='\(XMPPXML.escape(from))'"
            write("<iq type='result' id='\(id)'\(to)><query xmlns='http://jabber.org/protocol/disco#info'>"
                + "<identity category='client' type='phone' name='Dnevnik Private'/>"
                + "<feature var='http://jabber.org/protocol/disco#info'/></query></iq>")
            return
        }

        // Сообщения.
        guard stanza.hasPrefix("<message"),
              let bodyStart = stanza.range(of: "<body>") else { return }
        let bodyEnd = stanza.range(of: "</body>")
        let raw = String(stanza[bodyStart.upperBound..<(bodyEnd?.lowerBound ?? stanza.endIndex)])
        let body = XMPPXML.unescape(raw)
        guard !body.isEmpty else { return }

        let from = XMPPXML.attribute("from", in: stanza) ?? ""
        let to = XMPPXML.attribute("to", in: stanza) ?? ""
        let id = XMPPXML.attribute("id", in: stanza) ?? UUID().uuidString

        eventContinuation?.yield(.message(ChatMessage(
            id: id, from: from, to: to, body: body, timestamp: Date(), isOutgoing: false
        )))
    }

    // MARK: - Ping / реконнект

    private func startPing() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + config.pingInterval, repeating: config.pingInterval)
        timer.setEventHandler { [weak self] in
            let id = UUID().uuidString
            self?.write("<iq type='get' id='\(id)'><ping xmlns='urn:xmpp:ping'/></iq>")
        }
        timer.resume()
        pingTimer = timer
    }

    private func write(_ string: String) {
        do {
            try socket.write(Data(string.utf8))
        } catch {
            queue.async { [weak self] in
                self?.scheduleReconnect(error)
            }
        }
    }

    private func scheduleReconnect(_ error: Error?) {
        guard !isStopped else { return }
        if state == .connected {
            eventContinuation?.yield(.disconnected(error))
        }
        state = .idle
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
        socket.closeSocket()
        buffer.removeAll()
        boundJID = nil
        if !keepEvents {
            eventContinuation?.finish()
        }
    }

}
