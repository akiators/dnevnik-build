import XCTest
@testable import DnevnikPrivate

/// Тесты диплинков (карта роутов оригинала).
final class DeepLinkTests: XCTestCase {

    func testParseSimpleHostStyle() {
        XCTAssertEqual(DeepLink.parse(URL(string: "dnvdeeplink://diary")!), .diary)
        XCTAssertEqual(DeepLink.parse(URL(string: "dnvdeeplink://userfeed")!), .userfeed)
        XCTAssertEqual(DeepLink.parse(URL(string: "dnvdeeplink://settings")!), .settings)
    }

    func testParsePathStyle() {
        XCTAssertEqual(DeepLink.parse(URL(string: "dnvdeeplink:///marks")!), .marks)
        XCTAssertEqual(DeepLink.parse(URL(string: "dnvdeeplink:///communication/chats")!), .chats)
    }

    func testLessonDetailsWithParameter() {
        let link = DeepLink.parse(URL(string: "dnvdeeplink://lessonDetails?lessonId=12345")!)
        XCTAssertEqual(link, .lessonDetails(id: "12345"))
    }

    func testWebviewWithTargetURL() {
        let link = DeepLink.parse(URL(string: "dnvdeeplink://webview?url=https%3A%2F%2Fdnevnik.ru%2Fuser%2Fuser.aspx")!)
        guard case let .webview(url) = link else {
            return XCTFail("ожидался .webview")
        }
        XCTAssertEqual(url.absoluteString, "https://dnevnik.ru/user/user.aspx")
    }

    func testLoginByOneTimeToken() {
        let link = DeepLink.parse(URL(string: "dnvdeeplink://auto-login?token=abc123")!)
        XCTAssertEqual(link, .autoLogin(token: "abc123"))
    }

    func testWidgetRoutes() {
        XCTAssertEqual(DeepLink.parse(URL(string: "dnvdeeplink://parent/diaryWidgetSmall")!), .diary)
        XCTAssertEqual(DeepLink.parse(URL(string: "dnvdeeplink://parent/diaryWidgetLarge")!), .diary)
    }

    func testUnknownRoute() {
        guard case let .unhandled(path) = DeepLink.parse(URL(string: "dnvdeeplink://unknown/route")!) else {
            return XCTFail("ожидался .unhandled")
        }
        XCTAssertEqual(path, "unknown/route")
    }
}
