# API-Vertrag iOS-App ↔ Nextcloud-App „familientisch“

So erwartet die iOS-App die Schnittstelle. Die verbindliche Beschreibung der Serverseite liegt in
`nc_familytable/docs/API.md`; weicht sie ab, wird `Familientisch/API/NextcloudAPIClient.swift` angepasst.

## Grundlagen

- Basis: `{server}/index.php/apps/familientisch/api/v1`
- Anmeldung: Nextcloud Login Flow v2, danach bei jeder Anfrage
  `Authorization: Basic base64(loginName:appPassword)` und `OCS-APIREQUEST: true`
  (damit greift die CSRF-Prüfung nicht; im Controller `#[NoCSRFRequired]` bzw. `@CORS` nicht nötig).
- JSON in beide Richtungen, Feldnamen in camelCase, **keine** OCS-Hülle (`{ocs: {data: …}}`).
- Zeitpunkte als ISO 8601 mit Zeitzone, z. B. `2026-12-05T18:00:00+01:00`.
- Tage als `yyyy-MM-dd`, Wochen als ISO-Woche `2026-W49`.
- Fehler: passender HTTP-Status und `{"message": "Text für die Anzeige"}`.
  - 401 Anmeldung ungültig → App meldet ab
  - 403 Frist vorbei / keine Rechte → App zeigt `message`
  - 404 mit JSON → Objekt nicht gefunden; 404 ohne JSON → App „nicht installiert“
- Rechte prüft immer der Server. Die App blendet nur aus, was ohnehin nicht geht.

## Familie

| Methode | Pfad | Antwort |
|---|---|---|
| GET | `/families` | `[FamilySummary]` |
| GET | `/families/{fid}` | `FamilyDetail` |

```json
// FamilySummary
{"id": 1, "name": "Familie Muster", "role": "parent"}   // role: "parent" | "member"

// FamilyDetail
{
  "id": 1, "name": "Familie Muster", "role": "parent", "timezone": "Europe/Berlin",
  "members": [{"userId": "anna", "displayName": "Anna", "role": "parent"}],
  "meals": [{"key": "lunch", "label": "Mittagessen"}, {"key": "dinner", "label": "Abendessen"}]
}
```

## Wochenplan

| Methode | Pfad | Body | Antwort |
|---|---|---|---|
| GET | `/families/{fid}/plan?week=2026-W49` | | `WeekPlan` |
| POST | `/families/{fid}/proposals` | `{"date","meal","title","recipeId"?}` | `Proposal` (bei Duplikat: der vorhandene, mit eigener Stimme) |
| DELETE | `/families/{fid}/proposals/{pid}` | | leer |
| POST | `/families/{fid}/proposals/{pid}/vote` | | leer |
| DELETE | `/families/{fid}/proposals/{pid}/vote` | | leer |
| POST | `/families/{fid}/decisions` | `{"date","meal","proposalId"}` | leer (nur Eltern) |
| DELETE | `/families/{fid}/decisions?date=…&meal=…` | | leer (nur Eltern, „Ändern“) |
| GET | `/families/{fid}/cookbook/search?q=…` | | `[{"id","name","url"?}]` (leeres `q` = einige Rezepte) |

```json
// WeekPlan
{
  "week": "2026-W49",
  "deadline": "2026-11-27T18:00:00+01:00",   // Stichtag der Abstimmung für diese Woche
  "locked": false,                            // true, wenn Stichtag vorbei UND man kein Elternteil ist
  "days": [{
    "date": "2026-11-30",
    "meals": [{
      "key": "lunch", "label": "Mittagessen",
      "decision": {"proposalId": 3, "title": "Pfannkuchen", "recipeId": "12", "recipeUrl": null, "decidedBy": "Anna"},
      "proposals": [{
        "id": 3, "title": "Pfannkuchen", "recipeId": "12", "recipeUrl": null,
        "createdBy": "clara", "createdByName": "Clara",
        "votes": 2, "myVote": true, "voters": ["Clara", "Ben"],
        "canDelete": true                       // eigener Vorschlag oder Elternteil
      }]
    }]
  }]
}
```

`decision` ist `null`, solange nichts festgelegt ist. `recipeUrl` ist optional; ohne sie öffnet die App
`{server}/index.php/apps/cookbook/#/recipe/{recipeId}`.

## Einkaufsliste

| Methode | Pfad | Body | Antwort |
|---|---|---|---|
| GET | `/families/{fid}/shopping` | | `ShoppingList` |
| POST | `/families/{fid}/shopping/items` | `ItemDraft` | `ShoppingItem` |
| PATCH | `/families/{fid}/shopping/items/{iid}` | `ItemDraft` (nur geänderte Felder) | `ShoppingItem` |
| DELETE | `/families/{fid}/shopping/items/{iid}` | | leer |
| POST | `/families/{fid}/shopping/clear-done` | | leer |
| POST | `/families/{fid}/shopping/suggestions/{sid}/accept` | `{"haveQuantity": 0.5 \| null}` | `ShoppingItem` („Brauchen wir“ / „Teilweise“) |
| POST | `/families/{fid}/shopping/suggestions/{sid}/dismiss` | | leer („Haben wir“) |
| POST | `/families/{fid}/shopping/suggestions/accept-all` | | leer |
| PUT | `/families/{fid}/shopping/deadline` | `{"deadline": "…" \| null}` | leer (nur Eltern; `null` = ohne Frist) |

```json
// ShoppingList
{
  "deadline": "2026-12-05T18:00:00+01:00",   // Einkaufstermin oder null
  "locked": false,                            // Frist vorbei und kein Elternteil
  "items": [{
    "id": 10, "name": "Milch", "quantity": 1, "unit": "l", "haveQuantity": 0.5,
    "note": null, "done": false, "createdBy": "anna", "updatedAt": "2026-12-03T07:00:00+01:00"
  }],
  "suggestions": [{
    "id": 20, "name": "Mehl", "quantity": 250, "unit": "g", "raw": "250 g Mehl",
    "recipeTitle": "Pfannkuchen", "date": "2026-11-30", "meal": "dinner"
  }]
}

// ItemDraft (alle Felder optional)
{"name": "Milch", "quantity": 1, "unit": "l", "haveQuantity": 0.5, "note": "Bio", "done": false,
 "clientId": "UUID"}
```

### Teilmengen („1 l Milch brauchen wir, ½ l ist noch da“)

- `quantity` = benötigte Menge, `haveQuantity` = davon vorhanden, gleiche Einheit `unit`.
- Noch zu kaufen = `max(0, quantity − haveQuantity)`. Die App zeigt „noch 0,5 l · 0,5 von 1 l da“.
- Ist `haveQuantity ≥ quantity`, setzt die App zusätzlich `done: true`.
- Zutaten aus Rezepten: Der Server zerlegt die Zutatenzeile in `quantity`/`unit`/`name`, so gut es geht,
  und liefert den Originaltext in `raw`. Klappt das nicht, sind `quantity` und `unit` `null`.

### Felder löschen

Bei PATCH heißt ein fehlendes Feld „nicht ändern“. Zum Leeren schickt die App
`quantity: 0`, `haveQuantity: 0`, `unit: ""` bzw. `note: ""`; der Server speichert das als `null`.

### Offline

Die App speichert die Liste und eine Warteschlange von Änderungen lokal und überträgt sie in der
ursprünglichen Reihenfolge, sobald der Server erreichbar ist. Damit eine wiederholte Anlage keinen
doppelten Artikel erzeugt, schickt sie bei POST `clientId` mit. Der Server sollte bei bekannter
`clientId` (je Familie) den vorhandenen Artikel zurückgeben. DELETE auf einen schon gelöschten Artikel
darf 404 liefern, das ignoriert die App.
