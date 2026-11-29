import SwiftUI

/// События школы (карусель событий): GET `/events-carousel-widget` —
/// тот же эндпоинт, что использует карусель виджетов оригинала.
/// Реконструкция полей — tolerant-рендер.
struct EventsView: View {
    @State private var events: [SchoolEvent] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    struct SchoolEvent: Identifiable {
        let id: String
        let title: String
        let text: String?
        let date: String?
        let imageUrl: String?
    }

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "calendar")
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
            } else if events.isEmpty {
                ContentUnavailableCompat(title: "Событий нет", subtitle: "Школа ещё не опубликовала события")
            } else {
                eventList
            }
        }
        .navigationTitle("События")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var eventList: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(events) { event in
                    VStack(alignment: .leading, spacing: 8) {
                        if let date = event.date, !date.isEmpty {
                            Text(date)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Text(event.title)
                            .font(.headline)
                        if let text = event.text, !text.isEmpty {
                            Text(text)
                                .font(.callout)
                                .foregroundColor(.secondary)
                                .lineLimit(4)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .themedCard()
                }
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .refreshable { await load() }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let data = try await APIClient.shared.request(area: .mobile, path: "events-carousel-widget")
            events = Self.parse(data)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    static func parse(_ data: Data) -> [SchoolEvent] {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var results: [SchoolEvent] = []

        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                let title = (dict["title"] as? String) ?? (dict["name"] as? String)
                    ?? (dict["caption"] as? String)
                let text = (dict["text"] as? String) ?? (dict["description"] as? String)
                    ?? (dict["body"] as? String)
                let date = (dict["date"] as? String) ?? (dict["startDate"] as? String)
                let image = (dict["imageUrl"] as? String) ?? (dict["image"] as? String)
                    ?? (dict["coverUrl"] as? String)
                if let title {
                    let idValue = (dict["id"] as? NSNumber)?.stringValue
                        ?? (dict["id"] as? String) ?? UUID().uuidString
                    results.append(SchoolEvent(
                        id: idValue,
                        title: title,
                        text: text,
                        date: date,
                        imageUrl: image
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
