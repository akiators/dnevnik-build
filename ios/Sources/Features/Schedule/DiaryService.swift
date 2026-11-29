import Foundation

/// Сетевой слой дневника: расписание недели, ДЗ, отметка выполнения.
/// Эндпоинты взяты из бинарника оригинала (`/diary-native-widget`,
/// `/homeworks/complete`). JSON-контракты реконструированы по именам
/// моделей оригинала (WidgetDiaryResponse/DiaryDayResponse/DiaryLessonResponse);
/// поля опциональны для устойчивости к расхождению — сверить при первом прогоне.

// MARK: - Модели (реконструкция по классам оригинала)

struct DiaryWeekResponse: Codable {
    let days: [DiaryDay]?

    var actualDays: [DiaryDay] { days ?? [] }
}

struct DiaryDay: Codable, Identifiable {
    let date: String?
    let lessons: [DiaryLesson]?

    var id: String { date ?? UUID().uuidString }
    var actualLessons: [DiaryLesson] { lessons ?? [] }
}

struct DiaryLesson: Codable, Identifiable {
    let serverId: Int?
    let subjectName: String?
    let subjectId: Int?
    let startTime: String?
    let endTime: String?
    let number: Int?
    let room: String?
    let teacherName: String?
    let topic: String?
    let homework: HomeworkInfo?
    let marks: [LessonMark]?

    /// Гибкое декодирование: поле идентификатора может прийти как `id`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        serverId = try c.decodeIfPresent(Int.self, forKey: .serverId) ?? c.decodeIfPresent(Int.self, forKey: .id)
        subjectName = try c.decodeIfPresent(String.self, forKey: .subjectName)
        subjectId = try c.decodeIfPresent(Int.self, forKey: .subjectId)
        startTime = try c.decodeIfPresent(String.self, forKey: .startTime)
        endTime = try c.decodeIfPresent(String.self, forKey: .endTime)
        number = try c.decodeIfPresent(Int.self, forKey: .number)
        room = try c.decodeIfPresent(String.self, forKey: .room)
        teacherName = try c.decodeIfPresent(String.self, forKey: .teacherName)
        topic = try c.decodeIfPresent(String.self, forKey: .topic)
        homework = try c.decodeIfPresent(HomeworkInfo.self, forKey: .homework)
        marks = try c.decodeIfPresent([LessonMark].self, forKey: .marks)
    }

    enum CodingKeys: String, CodingKey {
        case serverId = "serverId"
        case id
        case subjectName, subjectId, startTime, endTime, number, room, teacherName, topic, homework, marks
    }

    /// Явное кодирование — без опоры на синтез Encodable при кастомном init.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(serverId, forKey: .serverId)
        try c.encode(subjectName, forKey: .subjectName)
        try c.encode(subjectId, forKey: .subjectId)
        try c.encode(startTime, forKey: .startTime)
        try c.encode(endTime, forKey: .endTime)
        try c.encode(number, forKey: .number)
        try c.encode(room, forKey: .room)
        try c.encode(teacherName, forKey: .teacherName)
        try c.encode(topic, forKey: .topic)
        try c.encode(homework, forKey: .homework)
        try c.encode(marks, forKey: .marks)
    }

    /// Стабильный id для SwiftUI при отсутствии серверного.
    var id: String { "\(serverId ?? -1)-\(subjectName ?? "")-\(startTime ?? "")" }
}

struct HomeworkInfo: Codable, Identifiable {
    let id: Int?
    let description: String?
    let isCompleted: Bool?
    let attachments: [Attachment]?
}

struct Attachment: Codable, Identifiable {
    let id: Int?
    let name: String?
    let url: String?
}

struct LessonMark: Codable, Identifiable {
    let id: Int?
    let value: String?
    let weight: Int?
}

// MARK: - Сервис

enum DiaryService {
    /// Неделя дневника. Оригинал использует `/diary-native-widget` с
    /// заголовком `x-ios-diary-native-widget` и параметрами дат.
    static func week(start: Date) async throws -> DiaryWeekResponse {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        let startString = formatter.string(from: start)
        let end = Calendar.current.date(byAdding: .day, value: 6, to: start) ?? start
        let endString = formatter.string(from: end)

        let data = try await APIClient.shared.request(
            area: .diary,
            path: "diary-native-widget",
            query: [
                URLQueryItem(name: "startDate", value: startString),
                URLQueryItem(name: "endDate", value: endString),
            ],
            headers: ["x-ios-diary-native-widget": "1"]
        )
        return try JSONDecoder().decode(DiaryWeekResponse.self, from: data)
    }

    /// Отметить ДЗ выполненным: POST `/homeworks/complete`.
    static func completeHomework(id: Int) async throws {
        _ = try await APIClient.shared.request(
            area: .diary,
            path: "homeworks/complete",
            method: "POST",
            query: [URLQueryItem(name: "homeworkId", value: String(id))]
        )
    }

    /// Детали предмета: GET `/subject-details`.
    static func subjectDetails(subjectId: Int) async throws -> Data {
        try await APIClient.shared.request(
            area: .diary,
            path: "subject-details",
            query: [URLQueryItem(name: "subjectId", value: String(subjectId))]
        )
    }

    /// Детали оценок предмета: GET `/subject-marks-details`.
    static func subjectMarks(subjectId: Int) async throws -> Data {
        try await APIClient.shared.request(
            area: .diary,
            path: "subject-marks-details",
            query: [URLQueryItem(name: "subjectId", value: String(subjectId))]
        )
    }

    /// «Важные» работы (итоговые/контрольные): GET `/important-marks-details`.
    static func importantMarks() async throws -> Data {
        try await APIClient.shared.request(area: .diary, path: "important-marks-details")
    }
}
