import Foundation

// MARK: - Familie

enum FamilyRole: String, Codable, Hashable, Sendable {
    case parent
    case member
}

struct FamilySummary: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    var name: String
    var role: FamilyRole
}

struct FamilyMember: Codable, Identifiable, Hashable, Sendable {
    var id: String { userId }
    let userId: String
    var displayName: String
    var role: FamilyRole
}

struct MealSlot: Codable, Identifiable, Hashable, Sendable {
    var id: String { key }
    let key: String
    var label: String
}

struct FamilyDetail: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    var name: String
    var role: FamilyRole
    var members: [FamilyMember]
    var meals: [MealSlot]
    /// Zeitzone der Familie, z. B. "Europe/Berlin".
    var timezone: String?

    var isParent: Bool { role == .parent }
}

// MARK: - Wochenplan

struct WeekPlan: Codable, Hashable, Sendable {
    /// ISO-Woche, z. B. "2026-W49".
    let week: String
    /// Stichtag der Abstimmung für diese Woche.
    var deadline: Date?
    /// true, wenn der Stichtag vorbei ist (Kinder können dann nichts mehr ändern).
    var locked: Bool
    var days: [PlanDay]
}

struct PlanDay: Codable, Identifiable, Hashable, Sendable {
    var id: String { date }
    /// "yyyy-MM-dd"
    let date: String
    var meals: [PlanMeal]
}

struct PlanMeal: Codable, Identifiable, Hashable, Sendable {
    var id: String { key }
    let key: String
    var label: String
    var decision: Decision?
    var proposals: [Proposal]

    /// Vorschläge nach Stimmen sortiert, bei Gleichstand nach Titel.
    var rankedProposals: [Proposal] {
        proposals.sorted {
            if $0.votes != $1.votes { return $0.votes > $1.votes }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    /// Der Spitzenreiter, nur wenn er eindeutig vorne liegt.
    var leaderId: Int? {
        let ranked = rankedProposals
        guard let first = ranked.first, first.votes > 0 else { return nil }
        if ranked.count > 1, ranked[1].votes == first.votes { return nil }
        return first.id
    }
}

struct Proposal: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    var title: String
    var recipeId: String?
    var recipeUrl: URL?
    var createdBy: String
    var createdByName: String?
    var votes: Int
    var myVote: Bool
    var voters: [String]?
    var canDelete: Bool
}

struct Decision: Codable, Hashable, Sendable {
    var proposalId: Int?
    var title: String
    var recipeId: String?
    var recipeUrl: URL?
    var decidedBy: String?
}

struct NewProposal: Codable, Hashable, Sendable {
    var date: String
    var meal: String
    var title: String
    var recipeId: String?
}

struct Recipe: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var url: URL?
}

// MARK: - Einkaufsliste

struct ShoppingList: Codable, Hashable, Sendable {
    /// Einkaufstermin: bis dahin dürfen alle eintragen.
    var deadline: Date?
    /// true, wenn die Frist vorbei ist und man kein Elternteil ist.
    var locked: Bool
    var items: [ShoppingItem]
    var suggestions: [IngredientSuggestion]
}

struct ShoppingItem: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    var name: String
    /// Benötigte Menge, z. B. 1 (für 1 l).
    var quantity: Double?
    var unit: String?
    /// Davon schon vorhanden, z. B. 0.5 (l).
    var haveQuantity: Double?
    var note: String?
    var done: Bool
    var createdBy: String?
    var updatedAt: Date?
    /// Symbol vom Server (Emoji), sonst aus dem eingebauten Katalog
    var icon: String? = nil

    var amount: Quantity? {
        guard let quantity else { return nil }
        return Quantity(value: quantity, unit: unit)
    }

    /// Was noch eingekauft werden muss (benötigt minus vorhanden).
    var missingQuantity: Double? {
        guard let quantity else { return nil }
        return max(0, quantity - (haveQuantity ?? 0))
    }

    var isPartiallyAvailable: Bool {
        guard let quantity, let have = haveQuantity else { return false }
        return have > 0 && have < quantity
    }

    var isFullyAvailable: Bool {
        guard let quantity, let have = haveQuantity else { return false }
        return have >= quantity
    }
}

/// Zutat aus dem Wochenplan: „Haben wir das schon?“
struct IngredientSuggestion: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    var name: String
    var quantity: Double?
    var unit: String?
    /// Originaltext aus dem Rezept, z. B. "1/2 TL Salz".
    var raw: String?
    var recipeTitle: String?
    var date: String?
    var meal: String?
}

/// Felder zum Anlegen oder Ändern eines Artikels. `nil` heißt „nicht ändern“.
struct ShoppingItemDraft: Codable, Hashable, Sendable {
    var name: String?
    var quantity: Double?
    var unit: String?
    var haveQuantity: Double?
    var note: String?
    var done: Bool?
    /// Für Offline-Anlage: verhindert doppelte Artikel bei Wiederholung.
    var clientId: String?
}
