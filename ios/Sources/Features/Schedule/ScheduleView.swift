import SwiftUI

/// Вкладка «Дневник»: неделя уроков с ДЗ (аналог LessonsRouter).
struct ScheduleView: View {
    @EnvironmentObject private var appearance: AppearanceSettings

    @State private var weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: Date())!.start
    @State private var week: DiaryWeekResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?

    private var weekDays: [DiaryDay] { week?.actualDays ?? [] }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && week == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    errorState(errorMessage)
                } else {
                    dayList
                }
            }
            .navigationTitle("Дневник")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        shiftWeek(1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        shiftWeek(-1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                }
            }
            .task { await load() }
        }
    }

    private var dayList: some View {
        List {
            Section {
                Text(weekLabel)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(appearance.accent.color)
            }
            .listRowBackground(Color.clear)

            if weekDays.isEmpty {
                Section {
                    Text("В этой неделе уроков нет")
                        .foregroundColor(.secondary)
                }
            } else {
                ForEach(weekDays) { day in
                    daySection(day)
                }
            }
        }
        .refreshable { await load() }
    }

    @ViewBuilder
    private func daySection(_ day: DiaryDay) -> some View {
        Section(day.date ?? "—") {
            if day.actualLessons.isEmpty {
                Text("Нет уроков")
                    .foregroundColor(.secondary)
            } else {
                ForEach(day.actualLessons) { lesson in
                    NavigationLink {
                        LessonDetailView(lesson: lesson)
                    } label: {
                        lessonRow(lesson)
                    }
                }
            }
        }
    }

    private func lessonRow(_ lesson: DiaryLesson) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 2) {
                Text(lesson.startTime ?? "--:--")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                Text(lesson.endTime ?? "")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            .frame(width: 46)

            VStack(alignment: .leading, spacing: 3) {
                Text(lesson.subjectName ?? "Урок")
                    .font(.body.weight(.semibold))
                if let topic = lesson.topic, !topic.isEmpty {
                    Text(topic)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                if let hw = lesson.homework?.description, !hw.isEmpty {
                    Label(hw, systemImage: lesson.homework?.isCompleted == true ? "checkmark.circle.fill" : "book")
                        .font(.caption)
                        .foregroundColor(lesson.homework?.isCompleted == true ? .green : .secondary)
                        .lineLimit(2)
                }
                if let teacher = lesson.teacherName, !teacher.isEmpty {
                    Text(teacher)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
            if let mark = lesson.marks?.compactMap(\.value).first {
                Text(mark)
                    .font(.headline)
                    .foregroundColor(markColor(mark))
            }
        }
        .padding(.vertical, 2)
    }

    private func markColor(_ value: String) -> Color {
        switch value {
        case "5": return .green
        case "4": return .teal
        case "3", "2", "1": return .orange
        default: return .primary
        }
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.largeTitle)
                .foregroundColor(.secondary)
            Text(message)
                .multilineTextAlignment(.center)
                .font(.footnote)
                .foregroundColor(.secondary)
            Button("Повторить") { Task { await load() } }
                .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var weekLabel: String {
        let end = Calendar.current.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMMM"
        return "\(formatter.string(from: weekStart)) – \(formatter.string(from: end))"
    }

    private func shiftWeek(_ delta: Int) {
        weekStart = Calendar.current.date(byAdding: .day, value: delta * 7, to: weekStart) ?? weekStart
        Task { await load() }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            week = try await DiaryService.week(start: weekStart)
            WidgetSync.sync(studentName: KeychainStore.shared.get(SecureKeys.username) ?? "", from: week!)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

/// Экран урока: тема, ДЗ, отметки, файлы (аналог LessonDetails).
struct LessonDetailView: View {
    let lesson: DiaryLesson
    @State private var completing = false

    var body: some View {
        List {
            Section("Урок") {
                row("Предмет", lesson.subjectName)
                row("Время", [lesson.startTime, lesson.endTime].compactMap(\.self).joined(separator: " – "))
                if let room = lesson.room { row("Кабинет", room) }
                if let teacher = lesson.teacherName { row("Учитель", teacher) }
                if let topic = lesson.topic { row("Тема", topic) }
            }

            if let homework = lesson.homework, let description = homework.description, !description.isEmpty {
                Section("Домашнее задание") {
                    Text(description)
                    if homework.isCompleted == false, let id = homework.id {
                        Button {
                            complete(homeworkId: id)
                        } label: {
                            if completing {
                                ProgressView()
                            } else {
                                Label("Отметить выполненным", systemImage: "checkmark.circle")
                            }
                        }
                        .disabled(completing)
                    }
                    ForEach(homework.attachments ?? []) { attachment in
                        if let urlString = attachment.url, let url = URL(string: urlString) {
                            Link(destination: url) {
                                Label(attachment.name ?? "Файл", systemImage: "paperclip")
                            }
                        }
                    }
                }
            }

            if let marks = lesson.marks, !marks.isEmpty {
                Section("Отметки") {
                    ForEach(marks) { mark in
                        HStack {
                            Text(mark.value ?? "—")
                                .font(.headline)
                            Spacer()
                            if let weight = mark.weight {
                                Text("Вес \(weight)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(lesson.subjectName ?? "Урок")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, _ value: String?) -> some View {
        HStack {
            Text(title).foregroundColor(.secondary)
            Spacer()
            Text(value ?? "—")
                .multilineTextAlignment(.trailing)
        }
    }

    private func complete(homeworkId: Int) {
        completing = true
        Task {
            try? await DiaryService.completeHomework(id: homeworkId)
            await MainActor.run { completing = false }
        }
    }
}
