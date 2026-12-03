import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(ReminderScheduler.Key.voting) private var remindVoting = true
    @AppStorage(ReminderScheduler.Key.votingLead) private var votingLead = 120
    @AppStorage(ReminderScheduler.Key.shopping) private var remindShopping = true
    @AppStorage(ReminderScheduler.Key.shoppingLead) private var shoppingLead = 60
    @State private var confirmLogout = false

    private let leadOptions = [15, 30, 60, 120, 240, 1440]

    var body: some View {
        NavigationStack {
            Form {
                if let family = model.family {
                    Section {
                        if model.families.count > 1 {
                            Picker("Familie", selection: Binding(
                                get: { family.id },
                                set: { id in Task { await model.select(id) } }
                            )) {
                                ForEach(model.families) { Text($0.name).tag($0.id) }
                            }
                        } else {
                            LabeledContent("Familie", value: family.name)
                        }
                        LabeledContent("Deine Rolle", value: family.isParent ? "Elternteil" : "Mitglied")
                    } header: {
                        Text("Familie")
                    }

                    Section {
                        ForEach(family.members) { member in
                            HStack {
                                Image(systemName: member.role == .parent ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                                    .foregroundStyle(member.role == .parent ? Color.accentColor : .secondary)
                                Text(member.displayName)
                                Spacer()
                                if member.role == .parent {
                                    Text("Elternteil").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        Text("Mitglieder")
                    } footer: {
                        Text("Neue Mitglieder kommen über die Nextcloud-Gruppe dazu. Eltern, Mahlzeiten und Stichtag stellst du in der Nextcloud-App ein.")
                    }
                }

                Section {
                    Toggle("Ende der Abstimmung", isOn: $remindVoting)
                    if remindVoting {
                        Picker("Vorher erinnern", selection: $votingLead) {
                            ForEach(leadOptions, id: \.self) { Text(Self.leadLabel($0)).tag($0) }
                        }
                    }
                    Toggle("Einkaufstermin", isOn: $remindShopping)
                    if remindShopping {
                        Picker("Vorher erinnern", selection: $shoppingLead) {
                            ForEach(leadOptions, id: \.self) { Text(Self.leadLabel($0)).tag($0) }
                        }
                    }
                } header: {
                    Text("Erinnerungen")
                } footer: {
                    Text("Die Erinnerungen kommen von deinem iPhone selbst. Damit sie stimmen, öffne die App ab und zu.")
                }
                .onChange(of: [remindVoting, remindShopping]) { _, _ in reschedule() }
                .onChange(of: [votingLead, shoppingLead]) { _, _ in reschedule() }

                Section("Konto") {
                    if model.isDemo {
                        LabeledContent("Modus", value: "Demo")
                        Button("Demo beenden") { Task { await model.logout() } }
                    } else if let c = model.credentials {
                        LabeledContent("Server", value: c.server.host ?? c.server.absoluteString)
                        LabeledContent("Benutzer", value: c.loginName)
                        Link("Familientisch im Browser öffnen",
                             destination: c.server.appendingPathComponent("index.php/apps/familientisch/"))
                        Button("Abmelden", role: .destructive) { confirmLogout = true }
                    }
                }

                Section {
                    LabeledContent("Version", value: Self.version)
                }
            }
            .navigationTitle("Einstellungen")
            .confirmationDialog("Abmelden?", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Abmelden", role: .destructive) { Task { await model.logout() } }
            } message: {
                Text("Das App-Passwort wird widerrufen und die offline gespeicherte Liste gelöscht. Noch nicht übertragene Änderungen gehen verloren.")
            }
        }
    }

    private func reschedule() {
        Task { await model.updateReminders() }
    }

    static func leadLabel(_ minutes: Int) -> String {
        switch minutes {
        case ..<60: return "\(minutes) Minuten"
        case 60: return "1 Stunde"
        case 1440: return "1 Tag"
        default: return "\(minutes / 60) Stunden"
        }
    }

    static var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }
}
