import SwiftUI

/// Настройки типов push-уведомлений. Работает против реального
/// `/pushNotifications/settings` без знания схемы: серверный JSON
/// отображается как переключатели (bool-поля) и сохраняется обратно
/// с сохранением всех прочих полей. Контракт проявится при первом прогоне.
struct PushSettingsView: View {
    @State private var settingsJSON: [String: Any] = [:]
    @State private var orderedKeys: [String] = []
    @State private var isLoading = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var saveConfirmation: String?

    /// Человекочитаемые названия известных типов (по карте оригинала).
    private static let displayNames: [String: String] = [
        "marks": "Оценки",
        "grades": "Оценки",
        "homework": "Домашние задания",
        "homeworks": "Домашние задания",
        "schedule": "Расписание",
        "messages": "Сообщения",
        "chats": "Сообщения",
        "events": "События",
        "announcements": "Объявления",
        "proPush": "PRO-уведомления",
        "enabled": "Уведомления включены",
    ]

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "bell.badge")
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
            } else {
                settingsList
            }
        }
        .navigationTitle("Уведомления")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var settingsList: some View {
        Form {
            if orderedKeys.isEmpty {
                Section {
                    Text("Сервер не вернул настроек уведомлений.")
                        .foregroundColor(.secondary)
                }
            } else {
                Section("Типы уведомлений") {
                    ForEach(orderedKeys, id: \.self) { key in
                        if let value = settingsJSON[key] as? Bool {
                            Toggle(displayName(key), isOn: Binding(
                                get: { value },
                                set: { newValue in settingsJSON[key] = newValue }
                            ))
                        } else if let value = settingsJSON[key] as? String {
                            HStack {
                                Text(displayName(key)).foregroundColor(.secondary)
                                Spacer()
                                Text(value).foregroundColor(.primary)
                            }
                        }
                    }
                }
                Section {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Сохранить")
                        }
                    }
                    .disabled(isSaving || orderedKeys.isEmpty)
                    if let saveConfirmation {
                        Text(saveConfirmation)
                            .font(.footnote)
                            .foregroundColor(.green)
                    }
                }
            }
        }
    }

    private func displayName(_ key: String) -> String {
        if let known = Self.displayNames[key.lowercased()] { return known }
        // Неизвестные ключи показываем как есть — это реальные поля сервера.
        return key
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let data = try await PushAPI.settings()
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                settingsJSON = object
                orderedKeys = object.keys.sorted { ($0 == "enabled" ? "" : $0) < ($1 == "enabled" ? "" : $1) }
            } else {
                errorMessage = "Неожиданный формат ответа настроек"
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func save() async {
        isSaving = true
        saveConfirmation = nil
        do {
            let body = try JSONSerialization.data(withJSONObject: settingsJSON)
            try await PushAPI.updateSettings(body)
            saveConfirmation = "Сохранено"
        } catch {
            saveConfirmation = "Ошибка сохранения: \(error.localizedDescription)"
        }
        isSaving = false
    }
}
