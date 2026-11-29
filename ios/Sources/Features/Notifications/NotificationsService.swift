import Foundation
import UIKit
import UserNotifications

/// Регистрация push в APNs и отправка системного device token в API Дневника.
/// FCM/Firebase не используется: бэкенд Дневника получает raw APNs-токен
/// и рассылает уведомления напрямую через APNs.
final class NotificationsService {
    static let shared = NotificationsService()

    private(set) var deviceToken: Data?

    func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        if granted {
            await MainActor.run {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
        return granted
    }

    /// Вызывается из AppDelegate после регистрации в APNs.
    func didReceiveDeviceToken(_ token: Data) {
        deviceToken = token
        let hex = token.map { String(format: "%02x", $0) }.joined()
        // Токен не логируем полностью — только длина для диагностики.
        NSLog("[push] APNs token received, length=%d", hex.count)
        Task { try? await PushAPI.registerApple(deviceTokenHex: hex) }
    }

    func didFailRegistration(_ error: Error) {
        NSLog("[push] registration failed: %@", error.localizedDescription)
    }

    func clearTokenFromBackend() async {
        let hex = deviceToken?.map { String(format: "%02x", $0) }.joined()
        guard let hex else { return }
        try? await PushAPI.unregisterApple(deviceTokenHex: hex)
        deviceToken = nil
    }
}

/// Эндпоинты push API Дневника — VERIFIED (маршруты): POST/GET на
/// `/mobile/v10/pushNotifications/apple/register` отвечают 401 tokenRequired.
/// settings в живой пробе не найден (404 на v7–v10) — путь уточняется mitmproxy.
enum PushAPI {
    static func registerApple(deviceTokenHex: String) async throws {
        let body = try? JSONSerialization.data(withJSONObject: ["deviceToken": deviceTokenHex])
        _ = try await APIClient.shared.request(
            area: .mobile,
            path: "pushNotifications/apple/register",
            method: "POST",
            body: body,
            headers: ["Content-Type": "application/json"],
            authorized: true
        )
    }

    static func unregisterApple(deviceTokenHex: String) async throws {
        _ = try await APIClient.shared.request(
            area: .mobile,
            path: "pushNotifications/apple/unregister",
            query: [URLQueryItem(name: "deviceToken", value: deviceTokenHex)],
            authorized: true
        )
    }

    /// Серверные настройки типов уведомлений.
    /// COMPILED: маршрут не подтверждён живой пробой — сверить при mitmproxy.
    static func settings() async throws -> Data {
        try await APIClient.shared.request(area: .mobile, path: "pushNotifications/settings")
    }

    static func updateSettings(_ settings: Data) async throws {
        _ = try await APIClient.shared.request(
            area: .mobile,
            path: "pushNotifications/settings",
            method: "POST",
            body: settings,
            headers: ["Content-Type": "application/json"],
            authorized: true
        )
    }
}
