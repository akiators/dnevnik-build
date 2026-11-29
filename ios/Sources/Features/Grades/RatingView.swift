import SwiftUI

/// Рейтинг по «важным» работам: GET `/important-rating` (персональный,
/// параллель/предмет выбираются параметрами). Реконструкция полей —
/// tolerant-рендер с агрегацией, контракт сверяется при первом прогоне.
struct RatingView: View {
    @State private var entries: [RatingEntry] = []
    @State private var rawFallback: String?
    @State private var isLoading = false
    @State private var errorMessage: String?

    /// Строка рейтинга (реконструкция: позиция/имя/балл).
    struct RatingEntry: Identifiable {
        let id: String
        let place: Int?
        let name: String
        let score: Double?
    }

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "trophy")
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
            } else if entries.isEmpty {
                ContentUnavailableCompat(
                    title: "Рейтинг недоступен",
                    subtitle: rawFallback ?? "Данные появятся после синхронизации или рейтинг отключён"
                )
            } else {
                ratingList
            }
        }
        .navigationTitle("Рейтинг")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var ratingList: some View {
        List {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                HStack(spacing: 12) {
                    Text("\(entry.place ?? index + 1)")
                        .font(.headline)
                        .frame(width: 32)
                        .foregroundColor(placeColor(entry.place ?? index + 1))
                    Text(entry.name)
                        .lineLimit(1)
                    Spacer()
                    if let score = entry.score {
                        Text(String(format: "%.2f", score))
                            .font(.headline)
                            .monospacedDigit()
                    }
                }
            }
        }
        .refreshable { await load() }
    }

    private func placeColor(_ place: Int) -> Color {
        switch place {
        case 1: return .yellow
        case 2: return .gray
        case 3: return .orange
        default: return .secondary
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let data = try await APIClient.shared.request(area: .mobile, path: "important-rating")
            entries = Self.parse(data)
            if entries.isEmpty {
                rawFallback = String(data: data.prefix(400), encoding: .utf8)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    /// Толерантный разбор: ищем массив объектов с name/position/score-подобными полями.
    static func parse(_ data: Data) -> [RatingEntry] {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var results: [RatingEntry] = []

        func number(_ value: Any?) -> Double? {
            (value as? NSNumber)?.doubleValue ?? Double(value as? String ?? "")
        }
        func int(_ value: Any?) -> Int? {
            (value as? NSNumber)?.intValue ?? Int(value as? String ?? "")
        }

        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                let name = (dict["name"] as? String) ?? (dict["studentName"] as? String)
                    ?? (dict["fullName"] as? String) ?? (dict["displayName"] as? String)
                let place = int(dict["position"]) ?? int(dict["place"]) ?? int(dict["rank"])
                let score = number(dict["score"]) ?? number(dict["value"]) ?? number(dict["average"])
                if let name {
                    results.append(RatingEntry(
                        id: "\(place ?? 0)-\(name)-\(score ?? 0)",
                        place: place,
                        name: name,
                        score: score
                    ))
                }
                dict.values.forEach(walk)
            } else if let array = node as? [Any] {
                array.forEach(walk)
            }
        }
        walk(object)
        return results
    }
}
