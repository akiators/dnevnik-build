import UserNotifications

/// Расширение обработки push (mutable-content): загружает вложения
/// (изображения/файлы по `fileDownloadLink`/`imageAttachment` в payload)
/// и добавляет их к уведомлению. Поведение соответствует оригинальному
/// DnevnikRichNotificationService, но без AppMetrica внутри расширения.
final class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var bestAttempt: UNMutableNotificationContent?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        self.contentHandler = contentHandler

        let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        self.bestAttempt = content

        let userInfo = request.content.userInfo

        // Ключи вложений зафиксированы в оригинальном расширении
        // (`imageUrlKey` → AttachmentImageContainerModel).
        guard let link = attachmentLink(from: userInfo) else {
            finish()
            return
        }

        downloadAttachment(url: link) { [weak self] attachment in
            if let attachment {
                content.attachments = [attachment]
            }
            self?.finish()
        }

        // Оригинал подтверждает доставку через /push-notifications/set-as-received.
        if let notificationId = userInfo["pushNotificationId"] as? String {
            markAsReceived(notificationId: notificationId)
        }
    }

    private func finish() {
        if let contentHandler, let bestAttempt {
            contentHandler(bestAttempt)
        }
    }

    /// Токен и адрес — из shared keychain (как в оригинале).
    /// Наш вариант использует собственные ключи KeychainStore (сервис ru.dnevnikprivate.tokens).
    private func markAsReceived(notificationId: String) {
        guard let token = KeychainStore.shared.get(SecureKeys.accessToken) else { return }
        var components = URLComponents(url: APIClient.apiBase.appendingPathComponent("push-notifications/set-as-received"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "pushNotificationId", value: notificationId)]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: request).resume()
    }

    override func serviceExtensionTimeWillExpire() {
        // Вызовем обработчик с тем, что успели.
        if let contentHandler, let bestAttempt {
            contentHandler(bestAttempt)
        }
    }

    private func attachmentLink(from userInfo: [AnyHashable: Any]) -> URL? {
        let candidates = ["fileDownloadLink", "imageAttachment"]
        for key in candidates {
            if let urlString = userInfo[key] as? String, let url = URL(string: urlString),
               url.scheme == "https" {
                return url
            }
        }
        return nil
    }

    /// Скачивание вложения с ограничением размера и сохранением во временную папку.
    private func downloadAttachment(url: URL, completion: @escaping (UNNotificationAttachment?) -> Void) {
        let task = URLSession.shared.downloadTask(with: url) { location, response, _ in
            guard let location,
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  http.expectedContentLength <= 10 * 1024 * 1024 else {
                completion(nil)
                return
            }
            let identifier = UUID().uuidString
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(identifier)
            do {
                try FileManager.default.moveItem(at: location, to: tmp)
                let attachment = try UNNotificationAttachment(identifier: identifier, url: tmp)
                completion(attachment)
            } catch {
                try? FileManager.default.removeItem(at: tmp)
                completion(nil)
            }
        }
        task.resume()
    }
}
