import SwiftUI

/// Корневой роутер: вход или основной интерфейс (аналог LaunchRouter→AuthorizedRouter).
struct RootView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var appearance: AppearanceSettings
    @EnvironmentObject private var router: DeepLinkRouter

    var body: some View {
        Group {
            switch session.state {
            case .loading:
                ProgressView()
                    .progressViewStyle(.circular)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .unauthorized:
                LoginView()
            case .authorized:
                MainTabView()
            }
        }
        .themedChrome(appearance)
        .onOpenURL { url in
            router.handle(url)
        }
    }
}

/// Пять вкладок, как в оригинале: Важное · Дневник · Успеваемость · Общение · Профиль.
struct MainTabView: View {
    @EnvironmentObject private var appearance: AppearanceSettings
    @EnvironmentObject private var router: DeepLinkRouter

    var body: some View {
        TabView(selection: $router.selectedTab) {
            DashboardView()
                .tabItem { Label("Важное", systemImage: "sparkles") }
                .tag(DeepLinkRouter.Tab.important)
            ScheduleView()
                .tabItem { Label("Дневник", systemImage: "book.closed") }
                .tag(DeepLinkRouter.Tab.diary)
            GradesView()
                .tabItem { Label("Успеваемость", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(DeepLinkRouter.Tab.marks)
            CommunicationsView()
                .tabItem { Label("Общение", systemImage: "message") }
                .tag(DeepLinkRouter.Tab.communications)
            ProfileView()
                .tabItem { Label("Профиль", systemImage: "person.crop.circle") }
                .tag(DeepLinkRouter.Tab.profile)
        }
    }
}
