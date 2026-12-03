import Foundation

/// Fasst offene Artikel gleichen Namens zusammen („milch“, „Milch 75 ml von 150 ml“, „Milch 1,5 l von 2 l“
/// → ein Artikel „Milch 1,575 l von 2,15 l“). Mengen werden umgerechnet, wenn die Einheiten zusammenpassen.
enum ShoppingMerge {
    struct Step: Equatable {
        var keep: Int
        var draft: ShoppingItemDraft
        var remove: [Int]
    }

    static func plan(_ items: [ShoppingItem]) -> [Step] {
        let open = items.filter { !$0.done && $0.id > 0 }
        let groups = Dictionary(grouping: open) { ItemCatalog.normalize($0.name) }
        return groups.values
            .filter { $0.count > 1 }
            .compactMap(merge)
            .sorted { $0.keep < $1.keep }
    }

    /// Plan für eine Gruppe gleichnamiger Artikel; nil, wenn sich die Mengen nicht zusammenrechnen lassen.
    static func merge(_ group: [ShoppingItem]) -> Step? {
        let sorted = group.sorted { $0.id < $1.id }
        let withAmount = sorted.filter { $0.quantity != nil }
        // Bevorzugt den ältesten Artikel mit Menge behalten, sonst den ältesten überhaupt
        let keep = withAmount.first ?? sorted[0]
        var draft = ShoppingItemDraft()

        if withAmount.count > 1 {
            guard let total = sum(withAmount.map { Quantity(value: $0.quantity!, unit: $0.unit) }) else { return nil }
            let haves = withAmount.map { Quantity(value: $0.haveQuantity ?? 0, unit: $0.unit) }
            let have = sum(haves)?.converted(to: total.unit)?.value ?? 0
            draft.quantity = total.value
            draft.unit = total.unit ?? ""
            draft.haveQuantity = have >= total.value ? 0 : have
        }
        // Schöner Name (Großschreibung) und alle Notizen übernehmen
        let name = sorted.map(\.name).first { $0.first?.isUppercase == true } ?? keep.name
        if name != keep.name { draft.name = name }
        let notes = sorted.compactMap(\.note).filter { !$0.isEmpty }
        let joined = Array(NSOrderedSet(array: notes)).compactMap { $0 as? String }.joined(separator: " · ")
        if !joined.isEmpty, joined != (keep.note ?? "") { draft.note = joined }

        return Step(keep: keep.id, draft: draft, remove: sorted.map(\.id).filter { $0 != keep.id })
    }

    /// Summe in einer gemeinsamen Einheit; ab 1000 ml/g in l/kg. nil, wenn die Einheiten nicht zusammenpassen.
    static func sum(_ amounts: [Quantity]) -> Quantity? {
        guard let first = amounts.first else { return nil }
        if amounts.allSatisfy({ $0.unit?.lowercased() == first.unit?.lowercased() }) {
            return normalized(Quantity(value: amounts.reduce(0) { $0 + $1.value }, unit: first.unit))
        }
        let base = Quantity(value: 1, unit: first.unit).converted(to: "g") != nil ? "g"
            : Quantity(value: 1, unit: first.unit).converted(to: "ml") != nil ? "ml" : nil
        guard let base else { return nil }
        var total = 0.0
        for a in amounts {
            guard let c = a.converted(to: base) else { return nil }
            total += c.value
        }
        return normalized(Quantity(value: total, unit: base))
    }

    private static func normalized(_ q: Quantity) -> Quantity {
        switch q.unit?.lowercased() {
        case "ml" where q.value >= 1000: return Quantity(value: q.value / 1000, unit: "l")
        case "g" where q.value >= 1000: return Quantity(value: q.value / 1000, unit: "kg")
        default: return q
        }
    }
}
