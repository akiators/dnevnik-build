import SwiftUI

/// Вкладка «Общение»: контакты мессенджера Дневника (`/chat/contactlist`)
/// и переписка через XMPP-транспорт (креды `/chat/credentials`).
struct CommunicationsView: View {
    @State private var contacts: [ChatContact] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    /// Контакт мессенджера. Имена полей — реконструкция, опциональны.
    struct ChatContact: Codable, Identifiable {
        let id: Int?
        let name: String?
        let firstName: String?
        let lastName: String?
        let role: String?
        let jid: String?
        let jabberJid: String?

        var displayName: String {
            name
                ?? [firstName, lastName].compactMap(\.self).joined(separator: " ")
                ?? "Без имени"
        }

        /// XMPP-адрес контакта, если приходит в contactlist (иначе переписка недоступна).
        var resolvedJID: String? {
            let candidate = jid ?? jabberJid
            return (candidate?.isEmpty == false) ? candidate : nil
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && contacts.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "message")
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
                    contactList
                }
            }
            .navigationTitle("Общение")
            .task { await load() }
        }
    }

    private var contactList: some View {
        List {
            Section("Контакты") {
                if contacts.isEmpty {
                    Text("Контакты появятся после синхронизации")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(contacts) { contact in
                        if let jid = contact.resolvedJID {
                            NavigationLink {
                                ChatThreadView(contactName: contact.displayName, contactJID: jid)
                            } label: {
                                contactRow(contact)
                            }
                        } else {
                            contactRow(contact)
                        }
                    }
                }
            }
            Section {
                Text("XMPP-транспорт реализован; адрес сервера уточняется сверкой контракта /chat/credentials при первом прогоне.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .refreshable { await load() }
    }

    private func contactRow(_ contact: ChatContact) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle.fill")
                .font(.title2)
                .foregroundColor(.secondary)
            Text(contact.displayName)
            Spacer()
            if let role = contact.role, !role.isEmpty {
                Text(role)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    /// Толерантная выборка массива контактов из ответа (в корне или под key).
    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let data = try await APIClient.shared.request(area: .mobile, path: "chat/contactlist")
            contacts = Self.decodeContacts(from: data)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    static func decodeContacts(from data: Data) -> [ChatContact] {
        let decoder = JSONDecoder()
        if let direct = try? decoder.decode([ChatContact].self, from: data) {
            return direct
        }
        if let wrapped = try? decoder.decode([String: [ChatContact]].self, from: data) {
            for key in ["contacts", "items", "data", "contactList"] {
                if let list = wrapped[key] { return list }
            }
            return wrapped.values.first ?? []
        }
        return []
    }
}
