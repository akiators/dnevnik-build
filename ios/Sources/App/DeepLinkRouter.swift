import SwiftUI

/// Роутер диплинков: маршрутизация dnvdeeplink:// по вкладкам и экранам.
@MainActor
final class DeepLinkRouter: ObservableObject {
    /// Индексы вкладок MainTabView.
    enum Tab: Int {
        case important = 0, diary, marks, communications, profile
    }

    @Published var selectedTab: Tab = .important
    /// Урок, к которому ведёт диплинк lessonDetails (открывает Дневник).
    @Published var pendingLessonId: String?

    func handle(_ url: URL) {
        switch DeepLink.parse(url) {
        case .userfeed:
            selectedTab = .important
        case .diary, .diaryWidgetSmall, .diaryWidgetLarge:
            selectedTab = .diary
        case let .lessonDetails(id):
            selectedTab = .diary
            pendingLessonId = id
        case .marks, .marksList, .periodMarks, .ratingDetails, .groupRating:
            selectedTab = .marks
        case .chats, .events:
            selectedTab = .communications
        case .settings:
            selectedTab = .profile
        case let .loginByCode(code):
            Task { try? await AuthService.loginByQRCode(code) }
        case let .loginByOneTimeToken(token), let .autoLogin(token):
            Task { try? await AuthService.loginByOneTimeToken(token) }
        case .tracker, .support, .webview, .homework, .unhandled:
            // Роуты без прямого аналога: вкладка не переключается.
            break
        }
    }
}
