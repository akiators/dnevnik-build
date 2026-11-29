import Foundation

/// Диплинки приложения. Схема `dnvdeeplink://` из оригинала сохранена,
/// маршруты соответствуют карте роутов оригинала (~30 шт.).
enum DeepLink: Equatable {
    case userfeed
    case diary
    case lessonDetails(id: String)
    case marks
    case marksList
    case homework
    case periodMarks
    case ratingDetails
    case groupRating
    case chats
    case events
    case tracker
    case settings
    case support
    case webview(url: URL)
    case loginByCode(code: String)
    case loginByOneTimeToken(token: String)
    case autoLogin(token: String)
    case unhandled(path: String)

    /// Парсит `dnvdeeplink://<route>?<params>` и https universal-links вида dnevnik.ru/...
    static func parse(_ url: URL) -> DeepLink {
        let path = url.path.isEmpty && url.host != nil
            ? "/" + url.host! // dnvdeeplink://diary
            : url.path        // dnvdeeplink:///diary или https://dnevnik.ru/diary
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []

        func param(_ name: String) -> String? {
            query.first(where: { $0.name == name })?.value
        }

        switch path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) {
        case "userfeed", "": return .userfeed
        case "diary", "diaryWidgetSmall", "diaryWidgetLarge": return .diary
        case "lessonDetails": return .lessonDetails(id: param("lessonId") ?? "")
        case "marks": return .marks
        case "marks-list": return .marksList
        case "homework": return .homework
        case "periodMarks": return .periodMarks
        case "ratingDetails": return .ratingDetails
        case "groupRating": return .groupRating
        case "communication/chats": return .chats
        case "communication/events": return .events
        case "tracker": return .tracker
        case "settings": return .settings
        case "support": return .support
        case "webview":
            if let target = param("url"), let targetURL = URL(string: target) {
                return .webview(url: targetURL)
            }
            return .unhandled(path: path)
        case "login/by-code": return .loginByCode(code: param("code") ?? "")
        case "login/by-one-time-token": return .loginByOneTimeToken(token: param("token") ?? "")
        case "auto-login": return .autoLogin(token: param("token") ?? "")
        default:
            let full = url.host.map { "\($0)\(path)" } ?? path
            return .unhandled(path: full)
        }
    }
}
