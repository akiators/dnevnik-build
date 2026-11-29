import SwiftUI

/// ViewModel переписки: держит транспорт, собирает события, хранит ленту сообщений.
@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var status: String = "Подключение…"
    @Published var isTransportUnavailable = false

    private let transport = ChatTransportService()
    private let contactJID: String

    init(contactJID: String) {
        self.contactJID = contactJID
    }

    func start() {
        Task {
            do {
                try await transport.start()
                await consumeEvents()
            } catch {
                status = error.localizedDescription
                isTransportUnavailable = true
            }
        }
    }

    func stop() {
        transport.stop()
    }

    func send(body: String) {
        guard !body.isEmpty else { return }
        Task {
            do {
                try await transport.send(to: contactJID, body: body)
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private func consumeEvents() async {
        for await event in transport.events {
            switch event {
            case .connected:
                status = "Подключено"
                isTransportUnavailable = false
            case let .disconnected(error):
                status = error?.localizedDescription ?? "Отключено"
            case let .message(message):
                messages.append(message)
            }
        }
    }
}

/// Экран переписки с одним контактом.
struct ChatThreadView: View {
    @StateObject private var viewModel: ChatViewModel
    @State private var draft = ""
    @EnvironmentObject private var appearance: AppearanceSettings

    private let contactName: String

    init(contactName: String, contactJID: String) {
        self.contactName = contactName
        _viewModel = StateObject(wrappedValue: ChatViewModel(contactJID: contactJID))
    }

    var body: some View {
        VStack(spacing: 0) {
            statusBanner

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(viewModel.messages) { message in
                            bubble(message)
                                .id(message.id)
                        }
                    }
                    .padding()
                }
                .onChange(of: viewModel.messages.count) { count in
                    if let last = viewModel.messages.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }

            inputBar
        }
        .navigationTitle(contactName)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { viewModel.start() }
        .onDisappear { viewModel.stop() }
    }

    private var statusBanner: some View {
        Text(viewModel.status)
            .font(.caption2)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(Color(uiColor: .secondarySystemBackground))
    }

    private func bubble(_ message: ChatMessage) -> some View {
        HStack {
            if message.isOutgoing { Spacer(minLength: 48) }
            VStack(alignment: message.isOutgoing ? .trailing : .leading, spacing: 2) {
                Text(message.body)
                    .padding(10)
                    .background(message.isOutgoing ? appearance.accent.color.opacity(0.2) : Color(uiColor: .secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                Text(message.timestamp, style: .time)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            if !message.isOutgoing { Spacer(minLength: 48) }
        }
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("Сообщение", text: $draft, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...4)

            Button {
                viewModel.send(body: draft)
                draft = ""
            } label: {
                Image(systemName: "paperplane.fill")
            }
            .disabled(draft.isEmpty || viewModel.isTransportUnavailable)
        }
        .padding(8)
        .background(Color(uiColor: .systemBackground))
    }
}
