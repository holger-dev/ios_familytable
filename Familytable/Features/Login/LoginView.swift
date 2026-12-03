import SafariServices
import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("lastServer") private var server = ""
    @State private var loginURL: IdentifiableURL?
    @State private var pollTask: Task<Void, Never>?
    @State private var isStarting = false
    @State private var error: String?


    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    header
                        .padding(.top, 32)

                    // Mit Nextcloud
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Mit Nextcloud", systemImage: "cloud")
                            .font(.headline)
                        Text("Die ganze Familie plant gemeinsam. Du meldest dich im Browser bei deiner Nextcloud an, die App bekommt ein eigenes App-Passwort, das du dort jederzeit widerrufen kannst.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        TextField("cloud.example.org", text: $server)
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.go)
                            .onSubmit(startLogin)
                            .padding(12)
                            .glassSurface(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        if let error {
                            Label(error, systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                        Button(action: startLogin) {
                            HStack {
                                if isStarting || pollTask != nil { ProgressView() }
                                Text(pollTask != nil ? "Warte auf Bestätigung im Browser …" : "Bei Nextcloud anmelden")
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                        }
                        .glassProminentButton()
                        .disabled(server.trimmingCharacters(in: .whitespaces).isEmpty || isStarting)
                        Text("Auf dem Server muss die App „Familytable“ installiert sein.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(20)
                    .glassSurface(RoundedRectangle(cornerRadius: 28, style: .continuous))

                    // Ohne Login
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Ohne Nextcloud", systemImage: "iphone")
                            .font(.headline)
                        Text("Wochenplan und Einkaufsliste nur auf diesem iPhone, ohne Konto und ohne Server.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button {
                            model.startLocal()
                        } label: {
                            Text(LocalAPIClient.hasLocalData ? "Weiter ohne Nextcloud" : "Ohne Nextcloud starten")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                        }
                        .glassButton()
                    }
                    .padding(20)
                    .glassSurface(RoundedRectangle(cornerRadius: 28, style: .continuous))

                }
                .padding(.horizontal, 20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                Button("Demo ansehen") { model.startDemo() }
                    .font(.subheadline)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(.bar)
            }
            .background(LoginBackground().ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
        }
        .sheet(item: $loginURL, onDismiss: {
            // Abgebrochen? Polling noch kurz weiterlaufen lassen, falls die Bestätigung gerade durch ist.
            Task {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if model.phase == .loggedOut { cancelLogin() }
            }
        }) { item in
            SafariView(url: item.url).ignoresSafeArea()
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: "fork.knife")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 88, height: 88)
                .background(Color.accentColor.gradient, in: Circle())
                .shadow(color: Color.accentColor.opacity(0.35), radius: 12, y: 6)
            Text("Familytable")
                .font(.largeTitle.bold())
            Text("Wochenplan, Abstimmung und Einkaufsliste für die ganze Familie.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
    }

    private func startLogin() {
        error = nil
        guard let url = LoginFlow.normalizeServer(server) else {
            error = LoginError.invalidServer.errorDescription
            return
        }
        server = url.host.map { h in url.path.isEmpty ? h : h + url.path } ?? server
        cancelLogin()
        isStarting = true
        Task {
            defer { isStarting = false }
            do {
                let flow = LoginFlow()
                let start = try await flow.start(server: url)
                loginURL = IdentifiableURL(url: start.login)
                pollTask = Task {
                    do {
                        let credentials = try await flow.poll(start)
                        loginURL = nil
                        model.loggedIn(credentials)
                    } catch is CancellationError {
                    } catch {
                        loginURL = nil
                        self.error = error.localizedDescription
                    }
                    pollTask = nil
                }
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? LoginError.noNextcloud.errorDescription
            }
        }
    }

    private func cancelLogin() {
        pollTask?.cancel()
        pollTask = nil
    }
}

/// Warmer Verlauf hinter den Glasflächen.
struct LoginBackground: View {
    var body: some View {
        LinearGradient(colors: [Color.accentColor.opacity(0.35), Color.accentColor.opacity(0.05), Color(.systemBackground)],
                       startPoint: .top, endPoint: .bottom)
    }
}

struct IdentifiableURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        return SFSafariViewController(url: url, configuration: config)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

#Preview {
    LoginView().environment(AppModel())
}
