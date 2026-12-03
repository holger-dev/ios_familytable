# Familientisch für iOS

Native SwiftUI-App zur Nextcloud-App [Familientisch](https://github.com/holger-dev/nc_familytable):
Essens-Wochenplan mit Vorschlägen und Abstimmung, Einkaufsliste mit Teilmengen, auch ohne Netz.

## Funktionen

- **Anmeldung** mit dem Nextcloud Login Flow v2. Das App-Passwort liegt im Schlüsselbund und wird beim Abmelden widerrufen.
- **Familien** wechseln (Patchwork), Rolle und Mitglieder ansehen.
- **Wochenplan** nach Kalenderwoche: Gerichte als Freitext oder aus dem Kochbuch vorschlagen, mit 👍 abstimmen,
  Spitzenreiter hervorgehoben, Eltern legen fest oder heben die Festlegung auf, 📖 öffnet das Rezept in Cookbook.
  Nach dem Stichtag können nur noch Eltern ändern.
- **Einkaufsliste**: Artikel mit Menge, Einheit und Notiz („1 l Milch“ wird automatisch zerlegt), abhaken,
  Erledigte ein-/ausblenden und entfernen, Zutaten aus dem Wochenplan mit „Brauchen wir“, „Teilweise“ und „Haben wir“,
  Einkaufstermin für Eltern, Zähler am Tab.
- **Teilmengen**: „1 l Milch brauchen wir, ½ l ist noch da“ → auf der Liste steht „noch 0,5 l“.
- **Offline**: Die Einkaufsliste funktioniert ohne Netz, Änderungen werden später in der richtigen Reihenfolge übertragen.
  Der Wochenplan wird zum Lesen zwischengespeichert.
- **Erinnerungen** (lokal): vor Ende der Abstimmung und vor dem Einkaufstermin, Vorlaufzeit einstellbar.
- **Ohne Nextcloud nutzen**: eigene Familie nur auf diesem iPhone (Name und Mahlzeiten einstellbar), ohne Konto und Server.
- **Demo-Modus** mit Beispieldaten (auch für die App-Prüfung durch Apple).
- **Liquid Glass** (iOS 26): Systemelemente automatisch, eigene Elemente über `Familientisch/Design/Glass.swift`; auf iOS 17–18 bleibt das bisherige Aussehen.

## Entwickeln

```sh
brew install xcodegen
xcodegen generate          # erzeugt Familientisch.xcodeproj (liegt nicht im Repo)
open Familientisch.xcodeproj
```

iOS 17+, Swift 5, keine externen Abhängigkeiten. Tests: `xcodebuild test -scheme Familientisch -destination 'platform=iOS Simulator,name=iPhone 16'`.

Aufbau:

| Ordner | Inhalt |
|---|---|
| `Familientisch/API` | `FamilientischAPI` (Protokoll), `NextcloudAPIClient` + `NextcloudDTOs`, `LocalAPIClient` (ohne Server/Demo), Login Flow v2, Schlüsselbund |
| `Familientisch/Models` | Datenmodelle (siehe `docs/API-CONTRACT.md`) |
| `Familientisch/Services` | `PlanStore`, `ShoppingStore` mit Offline-Warteschlange, Erinnerungen |
| `Familientisch/Features` | Oberflächen: Anmeldung, Wochenplan, Einkauf, Einstellungen |
| `Familientisch/Design` | Liquid-Glass-Helfer |
| `Familientisch/Util` | Mengen (Parsen, Formatieren), Kalenderwochen |

Die Schnittstelle zum Server ist in [docs/API-CONTRACT.md](docs/API-CONTRACT.md) beschrieben.

## TestFlight

Wie bei TD30s: auf dem Mac mit in Xcode angemeldetem Team `STPC9PGU2D`, automatische Signierung, keine API-Schlüssel nötig.

```sh
scripts/testflight.sh --nur-archiv   # Release-Build ohne Signatur (nur prüfen)
scripts/testflight.sh                # signieren und .ipa exportieren
scripts/testflight.sh --hochladen    # signieren und zu App Store Connect hochladen
```

Bundle-ID: `familytable.heidkamp.dev` (in `project.yml`, muss zur App in App Store Connect passen).
Die Build-Nummer ist Datum und Uhrzeit, die Version steht in `project.yml` (`MARKETING_VERSION`).
