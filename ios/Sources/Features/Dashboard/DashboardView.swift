import SwiftUI

/// Вкладка «Важное»: сводка дня — ближайшие уроки, ДЗ на завтра,
/// последние оценки (аналог ленты FeedRouter, без рекламных блоков).
struct DashboardView: View {
    @EnvironmentObject private var appearance: AppearanceSettings

    @State private var week: DiaryWeekResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?

    /// Сегодня и завтра — два дня для сводки.
    private var today: DiaryDay? {
        let todayString = Self.dayKey(Date())
        return week?.actualDays.first { Self.dayKey(fromISO: $0.date) == todayString }
    }

    private var tomorrow: DiaryDay? {
        let tomorrowString = Self.dayKey(Calendar.current.date(byAdding: .day, value: 1, to: Date())!)
        return week?.actualDays.first { Self.dayKey(fromISO: $0.date) == tomorrowString }
    }

    private var recentMarks: [DiaryLesson] {
        week?.actualDays
            .flatMap(\.actualLessons)
            .filter { !($0.marks ?? []).isEmpty } ?? []
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && week == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "sparkles")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        Button("Повторить") { Task { await load() } }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    feed
                }
            }
            .navigationTitle("Важное")
            .task { await load() }
        }
    }

    private var feed: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let today {
                    scheduleCard(title: "Сегодня", day: today)
                }
                if let tomorrow {
                    scheduleCard(title: "Завтра", day: tomorrow)
                }
                if !recentMarks.isEmpty {
                    marksCard
                }
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .refreshable { await load() }
    }

    private func scheduleCard(title: String, day: DiaryDay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(appearance.accent.color)
            if day.actualLessons.isEmpty {
                Text("Уроков нет")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                ForEach(day.actualLessons.prefix(5)) { lesson in
                    HStack {
                        Text(lesson.startTime ?? "")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .frame(width: 44, alignment: .leading)
                        Text(lesson.subjectName ?? "Урок")
                            .font(.callout)
                            .lineLimit(1)
                        Spacer()
                        if let mark = lesson.marks?.compactMap(\.value).first {
                            Text(mark)
                                .font(.footnote.weight(.bold))
                                .foregroundColor(.green)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themedCard()
    }

    private var marksCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Последние оценки")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(appearance.accent.color)
            ForEach(recentMarks.prefix(4)) { lesson in
                HStack {
                    Text(lesson.subjectName ?? "")
                        .font(.callout)
                        .lineLimit(1)
                    Spacer()
                    ForEach(lesson.marks ?? []) { mark in
                        Text(mark.value ?? "")
                            .font(.footnote.weight(.bold))
                            .padding(6)
                            .background(Color.green.opacity(0.15))
                            .clipShape(Circle())
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themedCard()
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            week = try await DiaryService.week(start: Calendar.current.dateInterval(of: .weekOfYear, for: Date())!.start)
            WidgetSync.sync(studentName: KeychainStore.shared.get(SecureKeys.username) ?? "", from: week!)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    /// Нормализация даты ответа (ISO/короткая) к ключу «день».
    private static func dayKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func dayKey(fromISO string: String?) -> String {
        guard let string else { return "" }
        if string.count >= 10 { return String(string.prefix(10)) }
        return string
    }
}
