import SwiftUI

/// Вкладка «Профиль»: аккаунты (переключение детей), настройки, выход.
struct ProfileView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var appearance: AppearanceSettings

    @State private var linkedUsers: [LinkedUser] = []
    @State private var username: String?
    @State private var isLoading = false

    /// Связанный аккаунт (мультиаккаунт). Поля — реконструкция, опциональны.
    struct LinkedUser: Codable, Identifiable {
        let id: Int?
        let name: String?
        let firstName: String?
        let lastName: String?
        let role: String?

        var displayName: String {
            name ?? [firstName, lastName].compactMap(\.self).joined(separator: " ") ?? "Аккаунт"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Аккаунт") {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.largeTitle)
                            .foregroundColor(appearance.accent.color)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(username ?? "Пользователь")
                                .font(.headline)
                            Text("Вход выполнен")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                if !linkedUsers.isEmpty {
                    Section("Связанные аккаунты") {
                        ForEach(linkedUsers) { user in
                            HStack {
                                Text(user.displayName)
                                Spacer()
                                if let role = user.role {
                                    Text(role)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }

                Section("Приложение") {
                    NavigationLink {
                        AppearanceSettingsView()
                    } label: {
                        Label("Внешний вид", systemImage: "paintbrush")
                    }
                    NavigationLink {
                        PushSettingsView()
                    } label: {
                        Label("Уведомления", systemImage: "bell")
                    }
                    NavigationLink {
                        RatingView()
                    } label: {
                        Label("Рейтинг", systemImage: "trophy")
                    }
                    NavigationLink {
                        EventsView()
                    } label: {
                        Label("События", systemImage: "calendar")
                    }
                }

                Section {
                    Button(role: .destructive) {
                        Task { await session.logout() }
                    } label: {
                        if isLoading {
                            ProgressView()
                        } else {
                            Label("Выйти", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    }
                }
            }
            .navigationTitle("Профиль")
            .task {
                username = KeychainStore.shared.get(SecureKeys.username)
                await loadLinkedUsers()
            }
            .refreshable { await loadLinkedUsers() }
        }
    }

    private func loadLinkedUsers() async {
        do {
            let data = try await AuthService.linkedUsers()
            linkedUsers = Self.decodeUsers(from: data)
        } catch {
            // Мультиаккаунт может быть недоступен — не критичная секция.
            linkedUsers = []
        }
    }

    static func decodeUsers(from data: Data) -> [LinkedUser] {
        let decoder = JSONDecoder()
        if let direct = try? decoder.decode([LinkedUser].self, from: data) {
            return direct
        }
        if let wrapped = try? decoder.decode([String: [LinkedUser]].self, from: data) {
            for key in ["users", "items", "data", "linkedUsers"] {
                if let list = wrapped[key] { return list }
            }
            return wrapped.values.first ?? []
        }
        return []
    }
}
