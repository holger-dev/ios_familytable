import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(ReminderScheduler.Key.voting) private var remindVoting = true
    @AppStorage(ReminderScheduler.Key.votingLead) private var votingLead = 120
    @AppStorage(ReminderScheduler.Key.shopping) private var remindShopping = true
    @AppStorage(ReminderScheduler.Key.shoppingLead) private var shoppingLead = 60
    @State private var confirmLogout = false
    @State private var confirmDeleteLocal = false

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
                        if model.isLocal {
                            NavigationLink("Name und Mahlzeiten") { LocalFamilyEditor(family: family) }
                        } else {
                            LabeledContent("Deine Rolle", value: family.isParent ? "Elternteil" : "Mitglied")
                        }
                    } header: {
                        Text("Familie")
                    }
                }

                if let family = model.family, family.isParent || family.shoppingDay != nil {
                    ShoppingDaySection(family: family)
                }

                if let family = model.family, family.isParent, model.mode == .nextcloud {
                    DisplayLinkSection(family: family)
                }

                if let family = model.family, !model.isLocal {
                    MembersSection(family: family)
                }

                Section {
                    if !model.isLocal {
                        Toggle("Ende der Abstimmung", isOn: $remindVoting)
                    }
                    if remindVoting && !model.isLocal {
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
                        Button("Demo beenden") { model.leave() }
                    } else if model.isLocal {
                        LabeledContent("Modus", value: "Nur auf diesem iPhone")
                        Button("Mit Nextcloud verbinden") { model.leave() }
                        Button("Lokale Daten löschen", role: .destructive) { confirmDeleteLocal = true }
                    } else if let c = model.credentials {
                        LabeledContent("Server", value: c.server.host ?? c.server.absoluteString)
                        LabeledContent("Benutzer", value: c.loginName)
                        Link("Familytable im Browser öffnen",
                             destination: c.server.appendingPathComponent("index.php/apps/familytable/"))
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
            .confirmationDialog("Lokale Daten löschen?", isPresented: $confirmDeleteLocal, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) { model.deleteLocalData() }
            } message: {
                Text("Wochenplan und Einkaufsliste auf diesem iPhone werden endgültig gelöscht.")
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

/// Name und Mahlzeiten der Familie, die nur auf diesem iPhone liegt.
struct LocalFamilyEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let family: FamilyDetail
    @State private var name: String
    @State private var meals: [String]

    init(family: FamilyDetail) {
        self.family = family
        _name = State(initialValue: family.name)
        _meals = State(initialValue: family.meals.map(\.label))
    }

    var body: some View {
        Form {
            Section("Name") {
                TextField("Meine Familie", text: $name)
            }
            Section {
                ForEach(meals.indices, id: \.self) { i in
                    TextField("Mahlzeit", text: $meals[i])
                }
                .onDelete { meals.remove(atOffsets: $0) }
                .onMove { meals.move(fromOffsets: $0, toOffset: $1) }
                if meals.count < 6 {
                    Button("Mahlzeit hinzufügen") { meals.append("") }
                }
            } header: {
                Text("Mahlzeiten pro Tag")
            } footer: {
                Text("1 bis 6 Mahlzeiten, z. B. Frühstück, Mittagessen, Abendessen. Vorschläge hängen an der Position: Wenn du die Reihenfolge änderst, wandern sie mit der Position, nicht mit dem Namen.")
            }
        }
        .navigationTitle("Familie")
        .toolbar {
            EditButton()
            Button("Sichern") {
                Task {
                    await model.updateLocalFamily(name: name, meals: meals)
                    dismiss()
                }
            }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty
                      || meals.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty })
        }
    }
}

/// Fester Einkaufstag, z. B. Samstag 10:00. Eltern stellen ihn ein, alle sehen ihn.
private struct ShoppingDaySection: View {
    @Environment(AppModel.self) private var model
    let family: FamilyDetail
    @State private var weekday: Int
    @State private var time: Date

    init(family: FamilyDetail) {
        self.family = family
        _weekday = State(initialValue: family.shoppingDay?.weekday ?? 0)
        let parts = (family.shoppingDay?.time ?? "10:00").split(separator: ":").compactMap { Int($0) }
        let date = Calendar.current.date(bySettingHour: parts.first ?? 10, minute: parts.count > 1 ? parts[1] : 0,
                                         second: 0, of: Date()) ?? Date()
        _time = State(initialValue: date)
    }

    var body: some View {
        Section {
            if family.isParent {
                Picker("Tag", selection: $weekday) {
                    Text("Kein fester Tag").tag(0)
                    ForEach(1...7, id: \.self) { Text(ShoppingDay.weekdayNames[$0 - 1]).tag($0) }
                }
                if weekday != 0 {
                    DatePicker("Uhrzeit", selection: $time, displayedComponents: .hourAndMinute)
                }
            } else if let day = family.shoppingDay {
                LabeledContent("Einkauf", value: day.label)
            }
            if let next = family.nextShopping {
                LabeledContent("Nächster Einkauf", value: DayFormat.deadline(next))
            }
        } header: {
            Text("Einkaufstag")
        } footer: {
            Text("Am Einkaufstag erinnert die App vorher daran, die Liste zu prüfen.")
        }
        .onChange(of: weekday) { _, _ in save() }
        .onChange(of: time) { _, _ in save() }
    }

    private func save() {
        guard family.isParent else { return }
        let comps = Calendar.current.dateComponents([.hour, .minute], from: time)
        let day = weekday == 0 ? nil
            : ShoppingDay(weekday: weekday, time: String(format: "%02d:%02d", comps.hour ?? 10, comps.minute ?? 0))
        guard day != family.shoppingDay else { return }
        Task { await model.setShoppingDay(day) }
    }
}

/// Link für ein Tablet am Kühlschrank: zeigt Wochenplan und Einkaufsliste im Browser, ohne Anmeldung.
private struct DisplayLinkSection: View {
    @Environment(AppModel.self) private var model
    let family: FamilyDetail
    @State private var confirmRevoke = false
    @State private var copied = false
    @State private var editingPin = false
    @State private var pinText = ""

    private var pinValid: Bool { (4...8).contains(pinText.count) && pinText.allSatisfy { $0.isASCII && $0.isNumber } }

    private var link: URL? { family.display?.enabled == true ? family.display?.url : nil }

    var body: some View {
        Section {
            if let link {
                ShareLink(item: link) { Label("Link teilen", systemImage: "square.and.arrow.up") }
                Button {
                    UIPasteboard.general.url = link
                    copied = true
                } label: {
                    Label(copied ? "Kopiert" : "Link kopieren", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                Toggle("Nur anzeigen (kein Abhaken)", isOn: Binding(
                    get: { family.display?.readonly ?? false },
                    set: { v in Task { await model.updateDisplay(pin: nil, readonly: v) } }))
                if family.display?.hasPin == true {
                    LabeledContent("PIN", value: "gesetzt")
                    Button("PIN ändern") { pinText = ""; editingPin = true }
                    Button("PIN entfernen") { Task { await model.updateDisplay(pin: "", readonly: nil) } }
                } else {
                    Button("PIN festlegen") { pinText = ""; editingPin = true }
                }
                Button("Neuen Link erzeugen") { Task { await model.setDisplayLink(true) } }
                Button("Link widerrufen", role: .destructive) { confirmRevoke = true }
            } else {
                Button {
                    Task { await model.setDisplayLink(true) }
                } label: {
                    Label("Link erzeugen", systemImage: "link.badge.plus")
                }
            }
        } header: {
            Text("Kühlschrank-Anzeige")
        } footer: {
            Text("Öffne den Link auf einem Tablet am Kühlschrank: Es zeigt Wochenplan und Einkaufsliste, ohne Anmeldung. Wer den Link hat, kann mitlesen. Mit PIN fragt die Anzeige einmal danach. Ein neuer Link macht den alten ungültig.")
        }
        .alert("PIN für die Anzeige", isPresented: $editingPin) {
            TextField("4 bis 8 Ziffern", text: $pinText).keyboardType(.numberPad)
            Button("Sichern") { Task { await model.updateDisplay(pin: pinText, readonly: nil) } }
                .disabled(!pinValid)
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Die Anzeige am Kühlschrank fragt einmal nach dieser PIN.")
        }
        .confirmationDialog("Link widerrufen?", isPresented: $confirmRevoke, titleVisibility: .visible) {
            Button("Widerrufen", role: .destructive) { Task { await model.setDisplayLink(false) } }
        } message: {
            Text("Die Anzeige am Kühlschrank funktioniert dann nicht mehr.")
        }
    }
}

/// Mitglieder der Familie. Eltern fügen Nextcloud-Konten hinzu, entfernen sie und vergeben die Elternrolle.
private struct MembersSection: View {
    @Environment(AppModel.self) private var model
    let family: FamilyDetail
    @State private var adding = false
    @State private var removing: FamilyMember?
    @State private var confirmLeave = false
    @State private var importMessage: String?

    private var canManage: Bool { family.isParent && model.mode == .nextcloud }
    @State private var nicknameFor: FamilyMember?
    @State private var nicknameText = ""

    /// Eltern für alle, jede Person für sich selbst
    private func canEditNickname(_ m: FamilyMember) -> Bool {
        model.mode == .nextcloud && (family.isParent || m.userId == model.me?.userId)
    }

    var body: some View {
        Section {
            ForEach(family.members) { member in
                HStack {
                    Image(systemName: member.role == .parent ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                        .foregroundStyle(member.role == .parent ? Color.accentColor : .secondary)
                    Text(member.shownName).lineLimit(1)
                    if member.userId == model.me?.userId {
                        Text("(du)").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(member.isOwner == true ? "Elternteil · angelegt" : member.role == .parent ? "Elternteil" : "")
                        .font(.caption).foregroundStyle(.secondary)
                    if canEditNickname(member) {
                        Menu {
                            Button("Spitzname …", systemImage: "face.smiling") {
                                nicknameFor = member
                                nicknameText = member.nickname ?? ""
                            }
                            if canManage && member.isOwner != true {
                            if member.role == .parent {
                                Button("Kein Elternteil mehr", systemImage: "person.crop.circle") {
                                    Task { await model.setParent(member, false) }
                                }
                            } else {
                                Button("Zum Elternteil machen", systemImage: "person.crop.circle.badge.checkmark") {
                                    Task { await model.setParent(member, true) }
                                }
                            }
                            if member.userId != model.me?.userId {
                                Button("Aus der Familie entfernen", systemImage: "person.badge.minus", role: .destructive) {
                                    removing = member
                                }
                            }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("\(member.displayName) bearbeiten")
                    }
                }
            }
            if canManage {
                Button {
                    adding = true
                } label: {
                    Label("Mitglied hinzufügen", systemImage: "person.badge.plus")
                }
                if family.groupId != nil {
                    Button {
                        Task { importMessage = await model.importGroupMembers() }
                    } label: {
                        Label("Neue aus der Gruppe übernehmen", systemImage: "person.3")
                    }
                }
            }
            if let me = model.me, me.isOwner != true, model.mode == .nextcloud {
                Button("Familie verlassen", role: .destructive) { confirmLeave = true }
            }
            if let importMessage {
                Text(importMessage).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Mitglieder")
        } footer: {
            Text(canManage
                 ? "Du kannst jedes Konto dieser Nextcloud hinzufügen. Eltern legen fest, verwalten Mitglieder und dürfen auch nach dem Stichtag noch ändern."
                 : model.isDemo ? "In der Demo nur zum Ansehen. Mit Nextcloud verwalten Eltern hier die Mitglieder."
                 : "Mitglieder und Eltern verwalten die Eltern der Familie.")
        }
        .sheet(isPresented: $adding) { AddMemberSheet() }
        .alert("Spitzname für \(nicknameFor?.displayName ?? "")",
               isPresented: Binding(get: { nicknameFor != nil }, set: { if !$0 { nicknameFor = nil } })) {
            TextField("z. B. 🦊 Fuchs", text: $nicknameText)
            Button("Sichern") {
                if let m = nicknameFor { Task { await model.setNickname(m, nicknameText) } }
            }
            if nicknameFor?.nickname != nil {
                Button("Entfernen", role: .destructive) {
                    if let m = nicknameFor { Task { await model.setNickname(m, nil) } }
                }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Bis zu 32 Zeichen, Emojis erlaubt. Erscheint in der App und auf der Kühlschrank-Anzeige.")
        }
        .confirmationDialog("\(removing?.displayName ?? "") entfernen?",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                if let m = removing { Task { await model.removeMember(m) } }
            }
        } message: {
            Text("Vorschläge, Stimmen und Einträge bleiben erhalten.")
        }
        .confirmationDialog("Familie verlassen?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Verlassen", role: .destructive) { Task { await model.leaveFamily() } }
        } message: {
            Text("Du siehst Plan und Liste von „\(family.name)“ dann nicht mehr. Eltern können dich wieder hinzufügen.")
        }
    }
}

/// Nextcloud-Konten suchen und aufnehmen.
private struct AddMemberSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [UserMatch] = []
    @State private var asParent = false
    @State private var added: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Als Elternteil", isOn: $asParent)
                }
                Section {
                    if query.trimmingCharacters(in: .whitespaces).count < 2 {
                        Text("Mindestens 2 Zeichen des Namens oder der Konto-ID eingeben.")
                            .foregroundStyle(.secondary)
                    } else if results.isEmpty {
                        Text("Niemand gefunden.").foregroundStyle(.secondary)
                    }
                    ForEach(results) { user in
                        Button {
                            Task {
                                await model.addMember(user, asParent: asParent)
                                added.insert(user.uid)
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(user.displayName).foregroundStyle(Color.primary)
                                    Text(user.uid).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: added.contains(user.uid) ? "checkmark.circle.fill" : "plus.circle")
                                    .foregroundStyle(added.contains(user.uid) ? Color.green : Color.accentColor)
                            }
                        }
                        .disabled(added.contains(user.uid))
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name oder Konto")
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .task(id: query) {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                results = await model.searchUsers(query)
            }
            .navigationTitle("Mitglied hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
            }
        }
    }
}
