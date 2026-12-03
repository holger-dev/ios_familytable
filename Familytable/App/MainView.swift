import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("selectedTab") private var tab = 0
    @AppStorage(KioskKey.active) private var kioskActive = false

    var body: some View {
        Group {
            if let family = model.family, let plan = model.plan, let shopping = model.shopping, kioskActive {
                KioskView(family: family, plan: plan, shopping: shopping)
                    .id(family.id)
            } else if let family = model.family, let plan = model.plan, let shopping = model.shopping {
                TabView(selection: $tab) {
                    PlanView(store: plan, family: family)
                        .tabItem { Label("Wochenplan", systemImage: "calendar") }
                        .tag(0)
                    ShoppingListView(store: shopping, family: family)
                        .tabItem { Label("Einkauf", systemImage: "cart") }
                        .badge(shopping.badgeCount)
                        .tag(1)
                    SettingsView()
                        .tabItem { Label("Einstellungen", systemImage: "gearshape") }
                        .tag(2)
                }
                .minimizingTabBar()
                .id(family.id)
            } else if model.isLoadingFamilies {
                ProgressView("Familien werden geladen …")
            } else {
                NoFamilyView()
            }
        }
        // Ansicht alle 30 Sekunden auffrischen
        .task(id: model.family?.id) {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard !Task.isCancelled else { break }
                await model.refresh()
            }
        }
    }
}

extension View {
    /// Familienwechsel oben links, nur wenn es mehr als eine Familie gibt
    /// (sonst bliebe ein leerer Platz in der Leiste).
    func familySwitcher() -> some View { modifier(FamilySwitcherModifier()) }
}

private struct FamilySwitcherModifier: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        if model.families.count > 1 {
            content.toolbar { FamilySwitcher() }
        } else {
            content
        }
    }
}

/// Familienwechsel oben in der Navigationsleiste (für Patchwork-Familien).
struct FamilySwitcher: ToolbarContent {
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if model.families.count > 1 {
                Menu {
                    ForEach(model.families) { f in
                        Button {
                            Task { await model.select(f.id) }
                        } label: {
                            if f.id == model.family?.id {
                                Label(f.name, systemImage: "checkmark")
                            } else {
                                Text(f.name)
                            }
                        }
                    }
                } label: {
                    Label(model.family?.name ?? "Familie", systemImage: "person.3")
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1)
                }
            }
        }
    }
}

struct NoFamilyView: View {
    @Environment(AppModel.self) private var model
    @State private var creating = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("Noch keine Familie", systemImage: "person.3")
            } description: {
                Text("Leg hier eine Familie an und füge in den Einstellungen Mitglieder hinzu. Oder lass dich von einem Elternteil hinzufügen.")
            } actions: {
                Button("Familie anlegen") { creating = true }
                    .buttonStyle(.borderedProminent)
                Button("Erneut laden") { Task { await model.refreshFamilies() } }
                if let server = model.credentials?.server {
                    Link("Nextcloud öffnen", destination: server.appendingPathComponent("index.php/apps/familytable/"))
                }
                Button("Abmelden", role: .destructive) { Task { await model.logout() } }
            }
            .alert("Familie anlegen", isPresented: $creating) {
                TextField("Name, z. B. Familie Muster", text: $newName)
                Button("Anlegen") {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { return }
                    Task { await model.createFamily(name: name) }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Du bist dann Elternteil und kannst Mitglieder hinzufügen.")
            }
        }
    }
}

/// Kleines Band, wenn der Server nicht erreichbar ist.
struct OfflineBanner: View {
    var pending: Int = 0

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
            Text(pending > 0 ? "Offline – \(pending) Änderung\(pending == 1 ? "" : "en") werden später übertragen" : "Offline – zuletzt gespeicherter Stand")
                .font(.footnote)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .foregroundStyle(.orange)
        .glassSurface(Capsule(), tint: .orange.opacity(0.25))
    }
}
