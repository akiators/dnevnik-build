import SwiftUI
import AuthenticationServices

/// Вход: логин/пароль, Госуслуги (ЕСИА), QR. Соответствует способам оригинала.
struct LoginView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var appearance: AppearanceSettings

    @State private var username = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showQRScanner = false
    @State private var esiaSession: ASWebAuthenticationSession?
    @State private var esiaAnchor = AuthPresentationAnchor()
    @State private var esiaRegions: [EsiaRegion] = []
    @State private var selectedRegion: EsiaRegion?

    /// Регион ЕСИА (реконструкция полей, опциональны).
    struct EsiaRegion: Codable, Identifiable, Hashable {
        let identifier: String?
        let name: String?

        enum CodingKeys: String, CodingKey {
            case identifier = "id"
            case name
        }

        var id: String { identifier ?? name ?? UUID().uuidString }
        var displayName: String { name ?? identifier ?? "—" }
        static func == (lhs: EsiaRegion, rhs: EsiaRegion) -> Bool { lhs.id == rhs.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    header

                    VStack(spacing: 12) {
                        TextField("Логин или e-mail", text: $username)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.username)

                        SecureField("Пароль", text: $password)
                            .textFieldStyle(.roundedBorder)
                            .textContentType(.password)

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundColor(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        Button {
                            loginWithCredentials()
                        } label: {
                            Group {
                                if isLoading {
                                    ProgressView()
                                        .progressViewStyle(.circular)
                                        .tint(.white)
                                } else {
                                    Text("Войти")
                                        .font(.headline)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isLoading || username.isEmpty || password.isEmpty)
                    }
                    .themedCard()
                    .padding(.horizontal)

                    VStack(spacing: 10) {
                        if !esiaRegions.isEmpty {
                            Menu {
                                Button("Без региона") {
                                    selectedRegion = nil
                                }
                                ForEach(esiaRegions) { region in
                                    Button(region.displayName) {
                                        selectedRegion = region
                                    }
                                }
                            } label: {
                                Label(selectedRegion?.displayName ?? "Регион ЕСИА", systemImage: "map")
                            }
                        }
                        Button {
                            startEsiaLogin()
                        } label: {
                            Label("Войти через Госуслуги", systemImage: "government")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            showQRScanner = true
                        } label: {
                            Label("Войти по QR-коду", systemImage: "qrcode.viewfinder")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)

                        NavigationLink("Восстановить доступ") {
                            RecoveryView()
                        }
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical, 32)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Вход")
            .navigationBarTitleDisplayMode(.inline)
            .task { await loadEsiaRegions() }
            .sheet(isPresented: $showQRScanner) {
                QRScannerView { code in
                    showQRScanner = false
                    loginWithQR(code)
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "graduationcap.fill")
                .font(.system(size: 44))
                .foregroundColor(appearance.accent.color)
            Text("Дневник")
                .font(.largeTitle.weight(.bold))
            Text("Приватный клиент")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
    }

    private func loginWithCredentials() {
        isLoading = true
        errorMessage = nil
        Task {
            do {
                try await AuthService.login(username: username, password: password)
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isLoading = false
                }
            }
        }
    }

    private func loginWithQR(_ code: String) {
        isLoading = true
        Task {
            do {
                try await AuthService.loginByQRCode(code)
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isLoading = false
                }
            }
        }
    }

    /// Список регионов ЕСИА (толерантно: массив {id,name} или обёртка).
    private func loadEsiaRegions() async {
        do {
            let data = try await APIClient.shared.request(
                path: "authorizations/esia/regions",
                authorized: false
            )
            esiaRegions = Self.decodeRegions(from: data)
        } catch {
            esiaRegions = [] // регион не критичен — вход работает и без списка
        }
    }

    static func decodeRegions(from data: Data) -> [EsiaRegion] {
        let decoder = JSONDecoder()
        if let direct = try? decoder.decode([EsiaRegion].self, from: data) {
            return direct
        }
        if let wrapped = try? decoder.decode([String: [EsiaRegion]].self, from: data) {
            for key in ["regions", "items", "data"] {
                if let list = wrapped[key] { return list }
            }
            return wrapped.values.first ?? []
        }
        return []
    }

    /// ЕСИА: веб-поток Госуслуг в ASWebAuthenticationSession.
    /// Схема коллбека — dnvdeeplink (как в оригинале); билет обменивается на токены.
    private func startEsiaLogin() {
        let callbackScheme = "dnvdeeplink"
        var components = URLComponents(string: "https://login.dnevnik.ru/esia/authorize")!
        if let region = selectedRegion?.identifier {
            components.queryItems = [URLQueryItem(name: "region", value: region)]
        }
        let esiaURL = components.url!
        let session = ASWebAuthenticationSession(url: esiaURL, callbackURLScheme: callbackScheme) { callbackURL, error in
            guard let callbackURL, error == nil else {
                Task { @MainActor in
                    errorMessage = error?.localizedDescription ?? "Вход через Госуслуги прерван"
                }
                return
            }
            // Билет ЕСИА приходит в параметрах коллбека.
            let query = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems
            guard let ticket = query?.first(where: { $0.name == "esiaTicket" || $0.name == "ticket" })?.value else {
                Task { @MainActor in
                    errorMessage = "Не получен билет ЕСИА"
                }
                return
            }
            Task {
                do {
                    try await AuthService.loginByEsiaTicket(ticket)
                } catch {
                    await MainActor.run {
                        errorMessage = error.localizedDescription
                    }
                }
            }
        }
        session.presentationContextProvider = esiaAnchor
        esiaSession = session
        session.start()
    }
}

/// Восстановление доступа — направляет на страницу оригинального сервиса.
struct RecoveryView: View {
    var body: some View {
        Link("Перейти на страницу восстановления login.dnevnik.ru/recovery",
             destination: URL(string: "https://login.dnevnik.ru/recovery")!)
            .padding()
            .navigationTitle("Восстановление доступа")
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// Якорь презентации для веб-потока ЕСИА.
final class AuthPresentationAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}
