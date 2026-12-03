import Foundation
import Observation

/// Einkaufsliste einer Familie. Funktioniert auch ohne Netz: Änderungen werden sofort angezeigt,
/// lokal gespeichert und übertragen, sobald der Server wieder erreichbar ist.
@MainActor
@Observable
final class ShoppingStore {
    let familyId: Int
    private let api: FamilytableAPI
    private var state: OfflineShoppingState
    private var syncTask: Task<Void, Never>?

    private(set) var isSyncing = false
    private(set) var isOffline = false
    var errorMessage: String?

    /// Was die Familie häufig einträgt (nur auf diesem Gerät).
    private(set) var usage: ItemUsage

    init(familyId: Int, api: FamilytableAPI) {
        self.familyId = familyId
        self.api = api
        self.usage = OfflineCache.load(ItemUsage.self, name: "usage-\(familyId)") ?? ItemUsage()
        self.state = OfflineCache.load(OfflineShoppingState.self, name: "shopping-\(familyId)") ?? OfflineShoppingState()
    }

    // MARK: Anzeige

    var list: ShoppingList { state.visible }
    var openItems: [ShoppingItem] { list.items.filter { !$0.done } }
    var doneItems: [ShoppingItem] { list.items.filter(\.done) }
    var suggestions: [IngredientSuggestion] { list.suggestions }
    var pendingCount: Int { state.pending.count }
    var lastSync: Date? { state.lastSync }
    /// Zähler am Tab: offene Artikel und Vorschläge.
    var badgeCount: Int { openItems.count + suggestions.count }

    // MARK: Änderungen

    func add(name: String, quantity: Double?, unit: String?, note: String?) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // Steht der Artikel schon offen auf der Liste? Dann nicht doppelt eintragen.
        if let existing = openItems.first(where: { ItemCatalog.normalize($0.name) == ItemCatalog.normalize(trimmed) }) {
            if let quantity, quantity != existing.quantity || unit != existing.unit {
                update(existing, ShoppingItemDraft(quantity: quantity, unit: unit ?? ""))
            }
            remember(trimmed, quantity, unit)
            return
        }
        let draft = ShoppingItemDraft(name: trimmed, quantity: quantity, unit: unit, haveQuantity: nil,
                                      note: note, done: nil, clientId: UUID().uuidString)
        perform(.create(tempId: state.makeTempId(), draft: draft))
        remember(trimmed, quantity, unit)
    }

    /// Schnell eintragen aus einem Vorschlag beim Tippen.
    func add(_ pick: QuickPick) {
        // Ein erledigter Artikel gleichen Namens wird wieder geöffnet statt neu angelegt
        if let done = doneItems.first(where: { ItemCatalog.normalize($0.name) == pick.id }) {
            var draft = ShoppingItemDraft(done: false)
            if let q = pick.quantity { draft.quantity = q; draft.unit = pick.unit ?? "" }
            draft.haveQuantity = 0
            update(done, draft)
            remember(pick.name, pick.quantity, pick.unit)
            return
        }
        add(name: pick.name, quantity: pick.quantity, unit: pick.unit, note: nil)
    }

    /// Vorschläge für das Eingabefeld (ohne Artikel, die schon offen auf der Liste stehen).
    func picks(for query: String) -> [QuickPick] {
        let onList = Set(openItems.map { ItemCatalog.normalize($0.name) })
        return QuickPicker.picks(for: query, usage: usage, excluding: onList)
    }

    func forget(_ pick: QuickPick) {
        usage.forget(name: pick.name)
        OfflineCache.save(usage, name: "usage-\(familyId)")
        Task { try? await api.forgetUsage(familyId: familyId, name: pick.name) }
    }

    private func remember(_ name: String, _ quantity: Double?, _ unit: String?) {
        usage.record(name: name, quantity: quantity, unit: unit)
        OfflineCache.save(usage, name: "usage-\(familyId)")
    }

    /// Text wie „1 l Milch“ oder „500 g Mehl“ zerlegen und eintragen.
    func addParsing(_ text: String) {
        let (q, rest) = Quantity.parseLeading(text)
        let name = rest.isEmpty ? text : rest
        add(name: name, quantity: q?.value, unit: q?.unit, note: nil)
    }

    func update(_ item: ShoppingItem, _ draft: ShoppingItemDraft) {
        perform(.update(itemId: item.id, draft: draft))
    }

    func toggle(_ item: ShoppingItem) {
        update(item, ShoppingItemDraft(done: !item.done))
    }

    /// Teilmenge vorhanden, z. B. 0,5 l von 1 l. Ist alles da, wird der Artikel abgehakt.
    func setHave(_ item: ShoppingItem, _ have: Double) {
        // Ist alles da, nur abhaken (der Server lehnt „vorhanden ≥ benötigt“ ab)
        if let q = item.quantity, have >= q {
            update(item, ShoppingItemDraft(haveQuantity: 0, done: true))
        } else {
            update(item, ShoppingItemDraft(haveQuantity: max(0, have)))
        }
    }

    func delete(_ item: ShoppingItem) {
        perform(.delete(itemId: item.id))
    }

    func clearDone() {
        perform(.clearDone)
    }

    func accept(_ suggestion: IngredientSuggestion, have: Double? = nil) {
        remember(suggestion.name, nil, nil)
        perform(.acceptSuggestion(suggestionId: suggestion.id, tempId: state.makeTempId(), haveQuantity: have))
    }

    func dismiss(_ suggestion: IngredientSuggestion) {
        perform(.dismissSuggestion(suggestionId: suggestion.id))
    }

    func acceptAll() {
        for s in suggestions { accept(s) }
    }

    func setDeadline(_ date: Date?) async {
        do {
            try await api.setShoppingDeadline(familyId: familyId, deadline: date)
            state.server.deadline = date
            persist()
            await sync()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Abgleich mit dem Plan gibt es nur mit Rezepten (Nextcloud bzw. Demo).
    var canSyncWithPlan: Bool { api.hasCookbook }

    /// Hat sich der Plan seit dem letzten Abgleich geändert?
    var planSync: PlanSyncState? { state.server.planSync }
    private(set) var isSyncingPlan = false

    /// Zutaten neu festgelegter Gerichte als Vorschläge holen, abgewählte entfernen.
    /// Eigene und erledigte Artikel bleiben. Gibt eine Meldung für die Anzeige zurück.
    func syncWithPlan(week: ISOWeek? = nil) async -> String? {
        isSyncingPlan = true
        defer { isSyncingPlan = false }
        await sync()   // erst eigene Änderungen übertragen
        do {
            let r = try await api.syncShoppingWithPlan(familyId: familyId, week: week)
            await sync()
            return Self.message(for: r)
        } catch let error as APIError where error.isTransient {
            isOffline = true
            errorMessage = "Ohne Verbindung kann die Liste nicht mit dem Plan abgeglichen werden."
        } catch {
            errorMessage = error.localizedDescription
        }
        return nil
    }

    static func message(for r: ShoppingSyncResult) -> String {
        if r.added == 0 && r.removed == 0 { return "Die Liste passt schon zum Plan." }
        var parts: [String] = []
        if r.added > 0 {
            parts.append(r.added == 1 ? "1 Zutat vorgeschlagen" : "\(r.added) Zutaten vorgeschlagen")
        }
        if r.removed > 0 {
            parts.append(r.removed == 1 ? "1 Zutat entfernt" : "\(r.removed) Zutaten entfernt")
        }
        var text = parts.joined(separator: ", ")
        if r.dishes > 0 { text += r.dishes == 1 ? " (1 Gericht)" : " (\(r.dishes) Gerichte)" }
        return text + "."
    }

    /// Doppelte Artikel (z. B. dreimal Milch) zu einem zusammenführen, nach denselben Regeln wie der Server.
    private func consolidateDuplicates() {
        // Mit Nextcloud führt der Server selbst zusammen (seit 0.5.0); hier nur ohne Server
        guard api is LocalAPIClient, state.pending.isEmpty, !state.server.locked else { return }
        let steps = ShoppingMerge.plan(state.server.items)
        guard !steps.isEmpty else { return }
        for step in steps {
            if step.draft != ShoppingItemDraft() { state.enqueue(.update(itemId: step.keep, draft: step.draft)) }
            for id in step.remove { state.enqueue(.delete(itemId: id)) }
        }
        persist()
        scheduleSync()
    }

    private func perform(_ op: PendingShoppingOp) {
        state.enqueue(op)
        persist()
        scheduleSync()
    }

    // MARK: Abgleich

    private func persist() {
        OfflineCache.save(state, name: "shopping-\(familyId)")
    }

    func scheduleSync() {
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    /// Erst offene Änderungen senden, dann den Stand vom Server holen.
    func sync() async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        while let op = state.pending.first {
            do {
                try await send(op)
                state.pending.removeFirst()
                persist()
            } catch let error as APIError where error.isTransient {
                isOffline = true
                return
            } catch {
                // Server lehnt ab (z. B. Frist vorbei): Änderung verwerfen und Bescheid sagen
                state.pending.removeFirst()
                persist()
                errorMessage = error.localizedDescription
            }
        }

        do {
            state.server = try await api.shoppingList(familyId: familyId)
            state.lastSync = Date()
            isOffline = false
            persist()
            consolidateDuplicates()
            // Gedächtnis der Familie vom Server (falls vorhanden) dazunehmen
            if let remote = try? await api.shoppingUsage(familyId: familyId), !remote.isEmpty {
                usage.merge(remote)
                OfflineCache.save(usage, name: "usage-\(familyId)")
            }
        } catch let error as APIError where error.isTransient {
            isOffline = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func send(_ op: PendingShoppingOp) async throws {
        switch op {
        case .create(let tempId, let draft):
            let item = try await api.addItem(familyId: familyId, draft)
            state.resolve(tempId: tempId, to: item.id)
            state.server.items.append(item)
            return
        case .update(let id, let draft):
            guard id > 0 else { return }
            do {
                let item = try await api.updateItem(familyId: familyId, itemId: id, draft)
                if let idx = state.server.items.firstIndex(where: { $0.id == id }) { state.server.items[idx] = item }
            } catch APIError.notFound {
                // Jemand anderes hat den Artikel inzwischen gelöscht oder zusammengeführt: Änderung still verwerfen
                state.server.items.removeAll { $0.id == id }
            }
            return
        case .delete(let id):
            guard id > 0 else { return }
            do {
                try await api.deleteItem(familyId: familyId, itemId: id)
            } catch APIError.notFound {
                // schon weg
            }
        case .clearDone:
            try await api.clearDone(familyId: familyId)
        case .acceptSuggestion(let sid, let tempId, let have):
            let item = try await api.acceptSuggestion(familyId: familyId, suggestionId: sid, haveQuantity: have)
            state.server.suggestions.removeAll { $0.id == sid }
            if let item {
                state.resolve(tempId: tempId, to: item.id)
                // Mit gleichnamigem offenem Artikel zusammengeführt: den vorhandenen ersetzen
                if let idx = state.server.items.firstIndex(where: { $0.id == item.id }) {
                    state.server.items[idx] = item
                } else {
                    state.server.items.append(item)
                }
            } else {
                // Schon genug da: Vorschlag ist weg, spätere Änderungen daran auch
                state.pending.removeAll { $0.touches(itemId: tempId) && $0 != op }
            }
            return
        case .dismissSuggestion(let sid):
            do {
                try await api.dismissSuggestion(familyId: familyId, suggestionId: sid)
            } catch APIError.notFound {
                // Festlegung wurde inzwischen aufgehoben
            }
        }
        // Bis zum nächsten Abruf auch im Serverstand nachziehen, damit nichts flackert
        OfflineShoppingState.apply(op, to: &state.server)
    }
}
