import SwiftUI
import UserNotifications

@main
struct DnevnikPrivateApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appearance = AppearanceSettings.shared
    @StateObject private var session = AppSession.shared
    @StateObject private var router = DeepLinkRouter()

    init() {
        // Телеметрии нет: никакие SDK не инициализируются, событий не отправляется.
        // Push — только системный APNs (см. NotificationsService).
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appearance)
                .environmentObject(session)
                .environmentObject(router)
                .preferredColorScheme(appearance.colorSchemeMode.resolved)
                .tint(appearance.accent.color)
        }
    }
}
