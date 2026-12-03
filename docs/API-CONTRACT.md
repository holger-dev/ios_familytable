# Schnittstelle zur Nextcloud-App

Verbindlich ist [`nc_familytable/docs/API.md`](https://github.com/holger-dev/nc_familytable/blob/feat/app-0.2/docs/API.md)
(API v1, Basis `{server}/index.php/apps/familientisch/api/v1`, Basic Auth mit App-Passwort, Header `OCS-APIREQUEST: true`).

Die App übersetzt die Antworten in `Familientisch/API/NextcloudDTOs.swift` in ihre eigenen Modelle.
Abweichungen zwischen Server und App:

| Server | App |
|---|---|
| Mahlzeit als Index `0, 1, …` | `MealSlot.key` / `PlanMeal.key` als String `"0", "1", …` |
| `canEdit` (Plan), `canAdd` (Einkauf) | `locked = !canEdit` bzw. `!canAdd` |
| `voteDeadline` (Plan) | `WeekPlan.deadline` |
| Vorschläge der Einkaufsliste sind Artikel mit `status = suggested`, `source` | `IngredientSuggestion`, `recipeTitle = source` |
| `voters: [{uid, displayName}]` | `[String]` (Anzeigenamen) |
| `null` löscht einen Wert (PATCH) | App setzt intern `0` bzw. `""`, `NCItemPatch` schickt daraus `null` |
| `haveQuantity ≥ quantity` wird abgelehnt (400) | App hakt stattdessen ab (`done: true`, `haveQuantity: null`) |
| `accept` liefert `{item \| null, removed}` | `acceptSuggestion` gibt `ShoppingItem?` zurück |
| Fehler `{"error": "…"}` | wird als Meldung angezeigt |

## Offline

Die App speichert Einkaufsliste und eine Warteschlange von Änderungen lokal und überträgt sie in der
ursprünglichen Reihenfolge, sobald der Server erreichbar ist (`Familientisch/Services/ShoppingOffline.swift`).
Neue Artikel tragen bis zur Antwort eine negative, vorläufige ID.

Offener Wunsch an den Server: Bei `POST …/shopping/items` ein optionales Feld `clientId` (UUID) annehmen und bei
Wiederholung derselben `clientId` den vorhandenen Artikel zurückgeben. Dann entstehen auch bei einer abgebrochenen
Verbindung keine doppelten Artikel. Die App schickt das Feld derzeit nicht mit.
