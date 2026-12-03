import Foundation

/// Eine Änderung an der Einkaufsliste, die noch zum Server muss.
/// Neue Artikel bekommen bis zur Antwort des Servers eine negative, vorläufige ID.
enum PendingShoppingOp: Codable, Hashable, Sendable {
    case create(tempId: Int, draft: ShoppingItemDraft)
    case update(itemId: Int, draft: ShoppingItemDraft)
    case delete(itemId: Int)
    case clearDone
    case acceptSuggestion(suggestionId: Int, tempId: Int, haveQuantity: Double?)
    case dismissSuggestion(suggestionId: Int)
}

/// Einkaufsliste mit Warteschlange für Änderungen ohne Netz.
/// Reine Logik ohne Netzwerk, damit sie sich testen lässt.
struct OfflineShoppingState: Codable, Hashable, Sendable {
    /// Letzter Stand vom Server.
    var server: ShoppingList
    /// Noch nicht übertragene Änderungen, in Reihenfolge.
    var pending: [PendingShoppingOp] = []
    var nextTempId: Int = -1
    var lastSync: Date?

    init(server: ShoppingList = ShoppingList(deadline: nil, locked: false, items: [], suggestions: [])) {
        self.server = server
    }

    /// Was die App anzeigt: Serverstand plus alle offenen Änderungen.
    var visible: ShoppingList {
        var list = server
        for op in pending { Self.apply(op, to: &list) }
        return list
    }

    // MARK: Änderungen aufnehmen

    mutating func makeTempId() -> Int {
        defer { nextTempId -= 1 }
        return nextTempId
    }

    mutating func enqueue(_ op: PendingShoppingOp) {
        switch op {
        case .update(let id, let draft):
            // Mehrere Änderungen am selben Artikel zusammenfassen
            if let idx = pending.lastIndex(where: {
                if case .update(let other, _) = $0 { return other == id }
                return false
            }), case .update(_, let old) = pending[idx],
               !pending[(idx + 1)...].contains(where: { $0.touches(itemId: id) }) {
                pending[idx] = .update(itemId: id, draft: old.merged(with: draft))
                return
            }
            // Änderung an einem noch nicht angelegten Artikel: direkt in die Anlage übernehmen
            if id < 0, let idx = pending.firstIndex(where: {
                if case .create(let t, _) = $0 { return t == id }
                return false
            }), case .create(let t, let old) = pending[idx] {
                pending[idx] = .create(tempId: t, draft: old.merged(with: draft))
                return
            }
        case .delete(let id) where id < 0:
            // Artikel war nie auf dem Server: alles dazu verwerfen
            let wasSuggestion = pending.contains {
                if case .acceptSuggestion(_, let t, _) = $0 { return t == id }
                return false
            }
            if !wasSuggestion {
                pending.removeAll { $0.touches(itemId: id) }
                return
            }
        default:
            break
        }
        pending.append(op)
    }

    // MARK: Nach Antwort des Servers

    /// Ersetzt eine vorläufige ID durch die echte, in allen späteren Änderungen.
    mutating func resolve(tempId: Int, to realId: Int) {
        pending = pending.map { $0.replacingItemId(tempId, with: realId) }
    }

    // MARK: Anwenden

    static func apply(_ op: PendingShoppingOp, to list: inout ShoppingList) {
        switch op {
        case .create(let tempId, let d):
            var item = ShoppingItem(id: tempId, name: d.name ?? "", quantity: nil, unit: nil, haveQuantity: nil,
                                    note: nil, done: false, createdBy: nil, updatedAt: Date())
            ShoppingItemDraft.apply(d, to: &item)
            list.items.append(item)
        case .update(let id, let d):
            if let idx = list.items.firstIndex(where: { $0.id == id }) {
                ShoppingItemDraft.apply(d, to: &list.items[idx])
            }
        case .delete(let id):
            list.items.removeAll { $0.id == id }
        case .clearDone:
            list.items.removeAll { $0.done }
        case .acceptSuggestion(let sid, let tempId, let have):
            guard let s = list.suggestions.first(where: { $0.id == sid }) else { return }
            list.suggestions.removeAll { $0.id == sid }
            if let q = s.quantity, let have, have >= q { return }   // schon genug da
            list.items.append(ShoppingItem(id: tempId, name: s.name, quantity: s.quantity, unit: s.unit,
                                           haveQuantity: (have ?? 0) > 0 ? have : nil,
                                           note: s.recipeTitle.map { "für \($0)" }, done: false,
                                           createdBy: nil, updatedAt: Date()))
        case .dismissSuggestion(let sid):
            list.suggestions.removeAll { $0.id == sid }
        }
    }
}

extension PendingShoppingOp {
    func touches(itemId: Int) -> Bool {
        switch self {
        case .create(let t, _): return t == itemId
        case .update(let id, _), .delete(let id): return id == itemId
        case .acceptSuggestion(_, let t, _): return t == itemId
        default: return false
        }
    }

    func replacingItemId(_ old: Int, with new: Int) -> PendingShoppingOp {
        switch self {
        case .update(let id, let d) where id == old: return .update(itemId: new, draft: d)
        case .delete(let id) where id == old: return .delete(itemId: new)
        default: return self
        }
    }
}

/// Speichert den Offline-Stand je Familie als JSON im Application-Support-Ordner.
enum OfflineCache {
    /// Trennt die Zwischenspeicher von Nextcloud, lokalem Modus und Demo.
    nonisolated(unsafe) static var namespace = "nextcloud"

    private static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Familientisch", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func url(_ name: String) -> URL {
        directory.appendingPathComponent(namespace + "-" + name + ".json")
    }

    static func load<T: Decodable>(_ type: T.Type, name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? NextcloudAPIClient.decoder.decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, name: String) {
        guard let data = try? NextcloudAPIClient.encoder.encode(value) else { return }
        try? data.write(to: url(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }
}
