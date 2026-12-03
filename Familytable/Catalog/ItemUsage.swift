import Foundation

/// Merkt sich, welche Artikel die Familie einträgt, damit sie beim nächsten Mal oben stehen.
/// Liegt nur auf diesem Gerät (je Modus und Familie getrennt).
struct ItemUsage: Codable, Hashable, Sendable {
    struct Entry: Codable, Hashable, Sendable {
        /// Schreibweise, wie sie zuletzt eingetragen wurde
        var name: String
        var count: Int
        var lastUsed: Date
        /// Zuletzt verwendete Menge und Einheit, z. B. 1 l
        var quantity: Double?
        var unit: String?
    }

    var entries: [String: Entry] = [:]

    mutating func record(name: String, quantity: Double?, unit: String?, at date: Date = Date()) {
        let key = ItemCatalog.normalize(name)
        guard !key.isEmpty else { return }
        var e = entries[key] ?? Entry(name: name, count: 0, lastUsed: date)
        e.name = name
        e.count += 1
        e.lastUsed = date
        if quantity != nil { e.quantity = quantity; e.unit = unit }
        entries[key] = e
    }

    /// Gedächtnis vom Server übernehmen: je Artikel gewinnt der höhere Zähler bzw. die jüngere Nutzung.
    mutating func merge(_ remote: [Entry]) {
        for r in remote {
            let key = ItemCatalog.normalize(r.name)
            guard !key.isEmpty else { continue }
            if var local = entries[key] {
                local.count = max(local.count, r.count)
                if r.lastUsed > local.lastUsed {
                    local.lastUsed = r.lastUsed
                    local.name = r.name
                    if r.quantity != nil { local.quantity = r.quantity; local.unit = r.unit }
                }
                entries[key] = local
            } else {
                entries[key] = r
            }
        }
    }

    mutating func forget(name: String) {
        entries[ItemCatalog.normalize(name)] = nil
    }

    /// Häufig und kürzlich genutzt zählt mehr (Halbwertszeit etwa drei Wochen).
    static func score(_ e: Entry, now: Date = Date()) -> Double {
        let days = max(0, now.timeIntervalSince(e.lastUsed) / 86_400)
        return Double(e.count) * pow(0.5, days / 21) + (days < 1 ? 0.5 : 0)
    }

    func top(_ limit: Int, now: Date = Date()) -> [Entry] {
        entries.values
            .sorted { Self.score($0, now: now) > Self.score($1, now: now) }
            .prefix(limit)
            .map { $0 }
    }

    func matching(_ query: String, now: Date = Date()) -> [Entry] {
        let q = ItemCatalog.normalize(query)
        guard !q.isEmpty else { return [] }
        return entries
            .filter { key, _ in key.hasPrefix(q) || key.split(separator: " ").contains { $0.hasPrefix(q) } || (q.count >= 3 && key.contains(q)) }
            .map(\.value)
            .sorted { Self.score($0, now: now) > Self.score($1, now: now) }
    }
}

/// Ein Vorschlag beim Eintippen: Name, Symbol und ggf. die zuletzt benutzte Menge.
struct QuickPick: Identifiable, Hashable, Sendable {
    var id: String { ItemCatalog.normalize(name) }
    let name: String
    let emoji: String?
    let category: ItemCategory
    var quantity: Double?
    var unit: String?
    /// true, wenn die Familie den Artikel schon öfter eingetragen hat
    var isFrequent: Bool

    var amountText: String? {
        quantity.map { Quantity(value: $0, unit: unit).formatted }
    }
}

enum QuickPicker {
    /// Für den Anfang, solange die App noch nichts gelernt hat.
    static let starters = ["Milch", "Brot", "Eier", "Butter", "Bananen", "Äpfel", "Tomaten", "Käse",
                           "Nudeln", "Joghurt", "Kaffee", "Toilettenpapier", "Gurke", "Zwiebeln", "Kartoffeln", "Wasser"]

    /// Vorschläge für die Eingabe: erst Gelerntes, dann Katalog, ohne Doppelte.
    /// Ist die Eingabe leer, kommen die häufigsten Artikel.
    static func picks(for query: String, usage: ItemUsage, excluding onList: Set<String> = [], limit: Int = 18) -> [QuickPick] {
        let (q, rest) = Quantity.parseLeading(query)
        let text = q == nil ? query : rest
        var result: [QuickPick] = []
        var seen = onList

        func add(_ p: QuickPick) {
            guard !seen.contains(p.id), result.count < limit else { return }
            seen.insert(p.id)
            result.append(p)
        }

        let learned = text.trimmingCharacters(in: .whitespaces).isEmpty ? usage.top(limit) : usage.matching(text)
        for e in learned {
            let c = ItemCatalog.match(e.name)
            add(QuickPick(name: e.name, emoji: c?.emoji, category: c?.category ?? .other,
                          quantity: q?.value ?? e.quantity, unit: q == nil ? e.unit : q?.unit, isFrequent: e.count >= 2))
        }
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            for name in starters {
                if let c = ItemCatalog.match(name) {
                    add(QuickPick(name: c.name, emoji: c.emoji, category: c.category, quantity: nil, unit: nil, isFrequent: false))
                }
            }
        }
        for c in ItemCatalog.search(text, limit: limit) {
            add(QuickPick(name: c.name, emoji: c.emoji, category: c.category,
                          quantity: q?.value, unit: q?.unit ?? (q != nil ? c.unit : nil), isFrequent: false))
        }
        return result
    }
}
