import WidgetKit
import SwiftUI

/// Общая структура данных виджета. Приложение кладёт её в App Group,
/// виджет только читает кэш — сетевых запросов из виджета нет.
struct WidgetDiaryData: Codable {
    var studentName: String
    var updated: Date
    var nextDayLessons: [WidgetLesson]
}

struct WidgetLesson: Codable, Identifiable {
    var id: String
    var subject: String
    var startTime: String
    var endTime: String
    var room: String?
    var homework: String?
}

/// Ключи App Group `group.ru.dnevnikprivate.widgets` (адаптация группы оригинала).
enum WidgetSharedKeys {
    static let appGroup = "group.ru.dnevnikprivate.widgets"
    static let diaryData = "widget.diaryData"

    static var container: UserDefaults? {
        UserDefaults(suiteName: appGroup)
    }
}

struct DiaryEntry: TimelineEntry {
    let date: Date
    let data: WidgetDiaryData?
}

struct DiaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> DiaryEntry {
        DiaryEntry(date: Date(), data: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (DiaryEntry) -> Void) {
        completion(DiaryEntry(date: Date(), data: Self.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DiaryEntry>) -> Void) {
        let entry = DiaryEntry(date: Date(), data: Self.load())
        // Обновление после следующей полуночи — данные приходят с push в приложение.
        let next = Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date().addingTimeInterval(86_400))
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    static func load() -> WidgetDiaryData? {
        guard let container = WidgetSharedKeys.container,
              let data = container.data(forKey: WidgetSharedKeys.diaryData) else { return nil }
        return try? JSONDecoder().decode(WidgetDiaryData.self, from: data)
    }
}

struct DiaryWidgetView: View {
    let entry: DiaryEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let data = entry.data {
                Text(data.studentName)
                    .font(.caption)
                    .foregroundColor(.secondary)
                if data.nextDayLessons.isEmpty {
                    Text("На завтра уроков нет")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(data.nextDayLessons.prefix(family == .systemSmall ? 2 : 4)) { lesson in
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(lesson.startTime)  \(lesson.subject)")
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                            if let hw = lesson.homework, !hw.isEmpty, family != .systemSmall {
                                Text(hw)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
                Text(entry.date, style: .time)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            } else {
                Spacer()
                Text("Откройте приложение, чтобы обновить дневник")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                Spacer()
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DiaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DnevnikPrivate.DiaryWidget", provider: DiaryProvider()) { entry in
            DiaryWidgetView(entry: entry)
        }
        .configurationDisplayName("Дневник")
        .description("Уроки и домашние задания на завтра")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct DnevnikWidgetBundle: WidgetBundle {
    var body: some Widget {
        DiaryWidget()
    }
}
