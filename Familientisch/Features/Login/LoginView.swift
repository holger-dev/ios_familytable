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
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "fork.knife.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(.tint)
                        Text("Familientisch")
                            .font(.largeTitle.bold())
                        Text("Wochenplan, Abstimmung und Einkaufsliste für die ganze Familie – mit deiner Nextcloud.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }

                Section {
                    TextField("cloud.example.org", text: $server)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit(startLogin)
                } header: {
                    Text("Adresse deiner Nextcloud")
                } footer: {
                    Text("Du meldest dich im Browser bei deiner Nextcloud an. Die App erhält dabei ein eigenes App-Passwort, das du dort jederzeit widerrufen kannst. Auf dem Server muss die App „Familientisch“ installiert sein.")
                }

                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button(action: startLogin) {
                        HStack {
                            Text("Anmelden")
                            Spacer()
                            if isStarting || pollTask != nil { ProgressView() }
                        }
                    }
                    .disabled(server.trimmingCharacters(in: .whitespaces).isEmpty || isStarting)

                    Button("Demo ansehen") { model.startDemo() }
                        .foregroundStyle(.secondary)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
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
