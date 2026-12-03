import SwiftUI
import LocalAuthentication

/// Einstellungen des Anzeigemodus (pro Gerät).
enum KioskKey {
    static let active = "kiosk.active"
    static let keepAwake = "kiosk.keepAwake"
    static let dimAtNight = "kiosk.dimAtNight"
    static let nightStart = "kiosk.nightStart"
    static let nightEnd = "kiosk.nightEnd"
    static let allowTicking = "kiosk.allowTicking"
    static let allowAdding = "kiosk.allowAdding"
    static let lockExit = "kiosk.lockExit"
}

enum KioskLock {
    /// Face ID, Touch ID oder Gerätecode. Ohne eingerichteten Code geht es ohne Abfrage.
    static func authenticate() async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return true }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                  localizedReason: "Anzeigemodus verlassen")) ?? false
    }
}

struct KioskSettingsView: View {
    @AppStorage(KioskKey.active) private var active = false
    @AppStorage(KioskKey.keepAwake) private var keepAwake = true
    @AppStorage(KioskKey.dimAtNight) private var dimAtNight = true
    @AppStorage(KioskKey.nightStart) private var nightStart = 22
    @AppStorage(KioskKey.nightEnd) private var nightEnd = 6
    @AppStorage(KioskKey.allowTicking) private var allowTicking = true
    @AppStorage(KioskKey.allowAdding) private var allowAdding = true
    @AppStorage(KioskKey.lockExit) private var lockExit = true

    var body: some View {
        Form {
            Section {
                Button {
                    active = true
                } label: {
                    Label("Anzeigemodus starten", systemImage: "play.rectangle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .glassProminentButton()
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text("Zeigt Wochenplan, Abstimmungen und Einkaufsliste im Vollbild, gedacht für ein iPad am Kühlschrank. Die App bleibt dabei normal angemeldet, es gibt keinen öffentlichen Link.")
            }

            Section("Bildschirm") {
                Toggle("Bildschirm bleibt an", isOn: $keepAwake)
                Toggle("Nachts abdunkeln", isOn: $dimAtNight)
                if dimAtNight {
                    Picker("Dunkel ab", selection: $nightStart) {
                        ForEach(18..<24, id: \.self) { Text("\($0):00 Uhr").tag($0) }
                    }
                    Picker("Hell ab", selection: $nightEnd) {
                        ForEach(4..<10, id: \.self) { Text("\($0):00 Uhr").tag($0) }
                    }
                }
            }

            Section {
                Toggle("Abhaken erlauben", isOn: $allowTicking)
                Toggle("Eintragen erlauben", isOn: $allowAdding)
                Toggle("Verlassen nur mit Face ID oder Code", isOn: $lockExit)
            } header: {
                Text("Was am Kühlschrank geht")
            } footer: {
                Text("Abstimmen geht immer: Tippe auf eine Mahlzeit.")
            }

            Section("Tipps") {
                Label("iPad am Strom lassen, sonst ist der Akku schnell leer.", systemImage: "powerplug")
                Label("Mit „Geführter Zugriff“ (Einstellungen → Bedienungshilfen) bleibt das iPad in dieser App.", systemImage: "lock.rectangle")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .navigationTitle("Anzeigemodus")
    }
}
