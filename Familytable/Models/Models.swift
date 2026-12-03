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

/// Nextcloud-Konto aus der Suche „Mitglied hinzufügen“
struct UserMatch: Codable, Identifiable, Hashable, Sendable {
    var id: String { uid }
    let uid: String
    let displayName: String
}

struct FamilyMember: Codable, Identifiable, Hashable, Sendable {
    var id: String { userId }
    let userId: String
    var displayName: String
    var role: FamilyRole
    /// Hat die Familie angelegt: immer Mitglied und Elternteil
    var isOwner: Bool? = nil
    /// Spitzname, z. B. „🦊 Fuchs“
    var nickname: String? = nil

    var shownName: String {
        guard let nickname, !nickname.isEmpty else { return displayName }
        return "\(nickname) (\(displayName))"
    }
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
    /// Fester Einkaufstag, z. B. Samstag 10:00
    var shoppingDay: ShoppingDay? = nil
    /// Nächster Einkauf laut Einkaufstag
    var nextShopping: Date? = nil
    /// Kühlschrank-Anzeige im Browser (Link nur für Eltern)
    var display: DisplayLink? = nil
    /// Verknüpfte Nextcloud-Gruppe (optional)
    var groupId: String? = nil

    var isParent: Bool { role == .parent }
}

struct DisplayLink: Codable, Hashable, Sendable {
    var enabled: Bool
    var url: URL?
    /// Anzeige ist mit einer PIN geschützt
    var hasPin: Bool? = nil
    /// Anzeige nur zum Lesen (kein Abhaken am Kühlschrank)
    var readonly: Bool? = nil
}

struct ShoppingDay: Codable, Hashable, Sendable {
    /// 1 = Montag … 7 = Sonntag
    var weekday: Int
    /// "10:00"
    var time: String

    static let weekdayNames = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    var label: String {
        let name = (1...7).contains(weekday) ? Self.weekdayNames[weekday - 1] : "?"
        return "\(name), \(time) Uhr"
    }

    /// Nächster Termin ab `from` (in der Zeitzone der App).
    func next(from date: Date = Date(), calendar: Calendar = ISOWeek.calendar) -> Date? {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        var comps = DateComponents()
        comps.weekday = weekday % 7 + 1   // Calendar: 1 = Sonntag
        comps.hour = parts[0]
        comps.minute = parts[1]
        return calendar.nextDate(after: date, matching: comps, matchingPolicy: .nextTime)
    }
}

/// Wo die Woche steht: abstimmen → festlegen → einkaufen.
enum PlanPhase: String, Codable, Hashable, Sendable {
    case voting, deciding, shopping, past
}

struct PlanStats: Codable, Hashable, Sendable {
    var slots: Int
    var decided: Int
    var undecidedWithLeader: Int
}

/// Hat sich der Wochenplan seit dem letzten Abgleich der Einkaufsliste geändert?
struct PlanSyncState: Codable, Hashable, Sendable {
    var pending: Bool
    var newDishes: Int
    var removedDishes: Int
}

struct ShoppingSyncResult: Codable, Hashable, Sendable {
    var added: Int
    var removed: Int
    var dishes: Int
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
    var phase: PlanPhase? = nil
    var stats: PlanStats? = nil
    var shoppingSync: PlanSyncState? = nil

    /// Phase und Zahlen; berechnet, falls der Server sie nicht liefert.
    var effectivePhase: PlanPhase {
        if let phase { return phase }
        if let week = ISOWeek(string: week), week < .current { return .past }
        let stats = effectiveStats
        guard let deadline else {
            // Ohne Stichtag (nur auf diesem iPhone): Phase ergibt sich aus dem Stand
            if stats.undecidedWithLeader > 0 { return .deciding }
            return stats.decided > 0 ? .shopping : .voting
        }
        if deadline > Date() { return .voting }
        return stats.undecidedWithLeader > 0 ? .deciding : .shopping
    }

    var effectiveStats: PlanStats {
        if let stats { return stats }
        let meals = days.flatMap(\.meals)
        return PlanStats(slots: meals.count,
                         decided: meals.filter { $0.decision != nil }.count,
                         undecidedWithLeader: meals.filter { $0.decision == nil && ($0.rankedProposals.first?.votes ?? 0) > 0 }.count)
    }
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
    /// Zutaten stehen auf der Einkaufsliste (nil: kein Rezept bzw. unbekannt)
    var onShoppingList: Bool? = nil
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
    var planSync: PlanSyncState? = nil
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
    /// Kommt aus dem Wochenplan (Zutat eines festgelegten Gerichts)
    var fromPlan: Bool? = nil
    /// z. B. „Pfannkuchen · Mo 07.12.“
    var source: String? = nil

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
