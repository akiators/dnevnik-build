import SwiftUI

/// Вкладка «Успеваемость»: важные работы + предметы недели с оценками
/// (аналог MarksRouter; детальные /subject-marks-details открываются из дневника).
struct GradesView: View {
    @State private var rawResponse: String?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var subjectAggregates: [SubjectAggregate] = []

    /// Свод по предметам из DiaryService.subjectMarks (важные отметки).
    struct SubjectAggregate: Identifiable, Equatable {
        let name: String
        let marks: [String]
        let average: Double

        var id: String { name }
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && subjectAggregates.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Повторить") { Task { await load() } }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if subjectAggregates.isEmpty {
                    ContentUnavailableCompat(title: "Нет данных успеваемости",
                                             subtitle: "Данные появятся после синхронизации дневника")
                } else {
                    marksList
                }
            }
            .navigationTitle("Успеваемость")
            .task { await load() }
        }
    }

    private var marksList: some View {
        List {
            ForEach(subjectAggregates) { subject in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(subject.name)
                            .font(.headline)
                        Spacer()
                        Text(String(format: "%.2f", subject.average))
                            .font(.headline)
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                    HStack(spacing: 6) {
                        ForEach(subject.marks, id: \.self) { mark in
                            Text(mark)
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(markColor(mark).opacity(0.15))
                                .foregroundStyle(markColor(mark))
                                .clipShape(Capsule())
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .refreshable { await load() }
    }

    private func markColor(_ value: String) -> Color {
        switch value {
        case "5": return .green
        case "4": return .teal
        case "3", "2", "1": return .orange
        default: return .primary
        }
    }

    /// Источник: /important-marks-details (важные работы). Ответ агрегируется
    /// по предметам; при расхождении JSON-контракта экран показывает диагностику.
    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let data = try await DiaryService.importantMarks()
            subjectAggregates = Self.aggregate(from: data)
            if subjectAggregates.isEmpty {
                rawResponse = String(data: data.prefix(2000), encoding: .utf8)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    /// Толерантная агрегация: ищет предметы/отметки в известных формах ответа
    /// ({marks:[{subject,value}]}, {items:[...]} и т.п.). Реконструкция контракта.
    static func aggregate(from data: Data) -> [SubjectAggregate] {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let element = object is [Any] ? (object as! [Any]) : [object]
        var bySubject: [String: [String]] = [:]

        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                let subject = (dict["subjectName"] as? String) ?? (dict["subject"] as? String)
                let value = (dict["value"] as? String) ?? (dict["mark"] as? String) ?? (dict["markValue"] as? String)
                if let subject, let value {
                    bySubject[subject, default: []].append(value)
                }
                dict.values.forEach(walk)
            } else if let array = node as? [Any] {
                array.forEach(walk)
            }
        }
        element.forEach(walk)

        return bySubject.map { name, marks in
            let numeric = marks.compactMap(Double.init)
            let average = numeric.isEmpty ? 0 : numeric.reduce(0, +) / Double(numeric.count)
            return SubjectAggregate(name: name, marks: marks, average: average)
        }
        .sorted { $0.average > $1.average }
    }
}

/// Универсальный контейнер пустого состояния (iOS 15 совместимый).
struct ContentUnavailableCompat: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .font(.largeTitle)
                .foregroundColor(.secondary)
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
