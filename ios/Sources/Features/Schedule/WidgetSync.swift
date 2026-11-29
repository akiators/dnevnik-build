import Foundation
import WidgetKit

/// Синхронизация дневника в виджет через App Group.
/// Структура согласована с Widget/DiaryWidget.swift (WidgetDiaryData).
enum WidgetSync {
    private static let appGroup = "group.ru.dnevnikprivate.widgets"
    private static let diaryKey = "widget.diaryData"

    struct Snapshot: Codable {
        var studentName: String
        var updated: Date
        var nextDayLessons: [Lesson]
    }

    struct Lesson: Codable, Identifiable {
        var id: String
        var subject: String
        var startTime: String
        var endTime: String
        var room: String?
        var homework: String?
    }

    /// Записывает уроки ближайшего дня в App Group и перезагружает таймлайн виджета.
    static func sync(studentName: String, from week: DiaryWeekResponse) {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        let tomorrow = formatter.string(from: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date())

        let lessons = week.actualDays
            .first { String($0.date?.prefix(10) ?? "") == tomorrow }?
            .actualLessons
            .map { lesson in
                Lesson(
                    id: lesson.id,
                    subject: lesson.subjectName ?? "Урок",
                    startTime: lesson.startTime ?? "",
                    endTime: lesson.endTime ?? "",
                    room: lesson.room,
                    homework: lesson.homework?.description
                )
            } ?? []

        let snapshot = Snapshot(studentName: studentName, updated: Date(), nextDayLessons: lessons)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }

        guard let container = UserDefaults(suiteName: appGroup) else { return }
        container.set(data, forKey: diaryKey)

        WidgetCenter.shared.reloadAllTimelines()
    }
}
