import XCTest
@testable import DnevnikPrivate

/// Тесты декодирования API-моделей и форм запросов.
final class ModelsTests: XCTestCase {

    func testAuthTokenResponseDecoding() throws {
        let json = #"{"accessToken":"abc","refreshToken":"xyz"}"#
        let tokens = try JSONDecoder().decode(AuthTokenResponse.self, from: Data(json.utf8))
        XCTAssertEqual(tokens.accessToken, "abc")
        XCTAssertEqual(tokens.refreshToken, "xyz")
    }

    func testAuthTokenResponseWithoutRefresh() throws {
        let json = #"{"accessToken":"abc"}"#
        let tokens = try JSONDecoder().decode(AuthTokenResponse.self, from: Data(json.utf8))
        XCTAssertEqual(tokens.accessToken, "abc")
        XCTAssertNil(tokens.refreshToken)
    }

    /// Форма ответа из VERIFIED живой пробы esia/regions.
    func testEsiaRegionsFromLiveProbeShape() throws {
        let json = """
        {"regions":[{"regionId":119,"esiaUrl":"https://aisgu-esia.dnevnik.ru/esia/tambovskaya?redirect_uri=https%3a%2f%2flogin.dnevnik.ru"}]}
        """
        let response = try JSONDecoder().decode(EsiaRegionsResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.regions.count, 1)
        XCTAssertEqual(response.regions[0].regionId, 119)
        XCTAssertEqual(response.regions[0].webAuthURL?.host, "aisgu-esia.dnevnik.ru")
    }

    /// DiaryLesson декодирует и serverId, и id (гибкий контракт).
    func testDiaryLessonFlexibleId() throws {
        let a = try JSONDecoder().decode(DiaryLesson.self, from: Data(#"{"id":7,"subjectName":"Алгебра"}"#.utf8))
        XCTAssertEqual(a.serverId, 7)
        let b = try JSONDecoder().decode(DiaryLesson.self, from: Data(#"{"serverId":9,"subjectName":"Химия"}"#.utf8))
        XCTAssertEqual(b.serverId, 9)
        let c = try JSONDecoder().decode(DiaryLesson.self, from: Data(#"{"subjectName":"Без id"}"#.utf8))
        XCTAssertNil(c.serverId)
        XCTAssertFalse(c.id.isEmpty)
    }

    /// Полный дневник: дни, уроки, ДЗ, отметки — tolerant к отсутствующим полям.
    func testDiaryWeekResponseDecoding() throws {
        let json = """
        {"days":[{"date":"2026-11-30","lessons":[
            {"id":1,"subjectName":"Русский язык","startTime":"08:30","endTime":"09:15",
             "homework":{"id":11,"description":"§5 упр.12","isCompleted":false},
             "marks":[{"id":3,"value":"5","weight":2}]}]}]}
        """
        let week = try JSONDecoder().decode(DiaryWeekResponse.self, from: Data(json.utf8))
        XCTAssertEqual(week.actualDays.count, 1)
        let lesson = week.actualDays[0].actualLessons[0]
        XCTAssertEqual(lesson.subjectName, "Русский язык")
        XCTAssertEqual(lesson.homework?.description, "§5 упр.12")
        XCTAssertEqual(lesson.marks?.first?.value, "5")
    }

    /// Контакты: массив в корне и под обёртками.
    func testContactsDecodingVariants() throws {
        let direct = #"[{"id":1,"name":"Мария"}]"#
        XCTAssertEqual(CommunicationsView.decodeContacts(from: Data(direct.utf8)).count, 1)
        let wrapped = #"{"contacts":[{"id":2,"firstName":"Иван","lastName":"Петров"}]}"#
        let contacts = CommunicationsView.decodeContacts(from: Data(wrapped.utf8))
        XCTAssertEqual(contacts.first?.displayName, "Иван Петров")
    }

    /// Связанные пользователи (мультиаккаунт).
    func testLinkedUsersDecodingVariants() throws {
        let wrapped = #"{"users":[{"id":5,"name":"Ребёнок"}]}"#
        XCTAssertEqual(ProfileView.decodeUsers(from: Data(wrapped.utf8)).count, 1)
    }

    /// Тела запросов авторизации: подтверждённые живой пробой имена полей.
    func testRequestContractsFieldNames() throws {
        let creds = try JSONSerialization.jsonObject(with: RequestContracts.byCredentials(username: "u", password: "p")!) as! [String: String]
        XCTAssertEqual(creds["userName"], "u", "сервер требует userName (VERIFIED 400-ошибкой)")
        XCTAssertEqual(creds["password"], "p")

        let refresh = try JSONSerialization.jsonObject(with: RequestContracts.byRefreshToken(refreshToken: "r")!) as! [String: String]
        XCTAssertEqual(refresh["refreshToken"], "r")

        let qr = try JSONSerialization.jsonObject(with: RequestContracts.byQRCode(code: "q")!) as! [String: String]
        XCTAssertEqual(qr["tokenRequest"], "q")
    }

    /// Зоны API: доказанные живой пробой базы.
    func testAPIAreas() {
        XCTAssertEqual(APIClient.Area.authV2.baseURL.absoluteString, "https://api.dnevnik.ru/v2")
        XCTAssertEqual(APIClient.Area.mobile.baseURL.absoluteString, "https://api.dnevnik.ru/mobile/v10")
        XCTAssertEqual(APIClient.Area.diary.baseURL.absoluteString, "https://api.dnevnik.ru/mobile/v10")
    }
}
