import Foundation

/// Ошибки сокета.
enum XMPPSocketError: LocalizedError {
    case notConnected
    case closed
    case tlsHandshakeFailed(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "Соединение с XMPP не установлено"
        case .closed: return "Соединение закрыто"
        case let .tlsHandshakeFailed(reason): return "TLS-рукопожатие XMPP не удалось: \(reason)"
        }
    }
}

/// TCP-сокет с STARTTLS на URLSessionStreamTask.
/// Secure Transport (SSLContext) недоступен из Swift, а Network.framework
/// не умеет повышать TLS в установленном соединении — поэтому системный
/// `URLSessionStreamTask.startTls()`: апгрейд с валидацией сертификата
/// по цепочке и имени хоста (политика ATS по умолчанию, отключать нельзя).
/// Внешний API синхронный (используется блокирующим read-потоком транспорта).
final class XMPPSocket {
    private var session: URLSession?
    private var task: URLSessionStreamTask?
    private let ioQueue = DispatchQueue(label: "ru.dnevnikprivate.chat.socket.io")
    private(set) var isTLS = false

    /// Подключение. URLSessionStreamTask устанавливает TCP лениво при первом I/O.
    func connect(host: String, port: UInt16) {
        let config = URLSessionConfiguration.ephemeral
        let session = URLSession(configuration: config)
        self.session = session
        if #available(iOS 17.0, *) {
            task = session.streamTask(with: NWEndpoint.hostPort(host: host, port: UInt16(port)))
        } else {
            // Устаревший вариант для iOS 16 (единственный в этой версии API).
            task = session.streamTask(withHostName: host, port: Int(port))
        }
        task?.resume()
    }

    /// STARTTLS-апгрейд. Валидация сертификата — системная, hostname задаётся
    /// при создании задачи. Результат рукопожатия проявится на следующем I/O
    /// (ошибка чтения → реконнект), как и в потоковом API Apple.
    func startTLS() {
        task?.startTls()
        isTLS = true
    }

    /// Блокирующее чтение (вызывается из read-потока транспорта).
    func read(maxBytes: Int = 16_384) throws -> Data {
        guard let task else { throw XMPPSocketError.notConnected }

        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<Data, Error>?

        ioQueue.async {
            task.readData(ofMinTimeout: 0, maxTimeout: 60) { data, error in
                if let data, !data.isEmpty {
                    result = .success(data.prefix(maxBytes))
                } else if let error {
                    result = .failure(error)
                } else {
                    result = .failure(XMPPSocketError.closed)
                }
                semaphore.signal()
            }
        }
        semaphore.wait()

        switch result {
        case let .success(data): return data
        case let .failure(error): throw error
        case .none: throw XMPPSocketError.closed
        }
    }

    /// Блокирующая запись (вызывается из serial-очереди транспорта).
    func write(_ data: Data) throws {
        guard let task else { throw XMPPSocketError.notConnected }

        let semaphore = DispatchSemaphore(value: 0)
        var errorResult: Error?

        ioQueue.async {
            task.write(data, timeout: 30) { error in
                errorResult = error
                semaphore.signal()
            }
        }
        semaphore.wait()

        if let errorResult {
            throw errorResult
        }
    }

    func closeSocket() {
        task?.cancel()
        task = nil
        session?.invalidateAndCancel()
        session = nil
        isTLS = false
    }

    deinit {
        closeSocket()
    }
}
