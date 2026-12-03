import Foundation

/// Läuft komplett im Speicher. Für die Vorschau in Xcode, für Tests und für „Demo ansehen“
/// auf dem Anmeldebildschirm (auch für die App-Prüfung durch Apple).
actor DemoAPIClient: FamilientischAPI {
    private var familyList: [FamilyDetail]
    private var proposals: [Int: [String: [Proposal]]] = [:]   // familyId → "date|meal" → Vorschläge
    private var decisions: [Int: [String: Decision]] = [:]
    private var lists: [Int: ShoppingList] = [:]
    private var nextId = 1000
    private let me = "ich"

    init() {
        let meals = [MealSlot(key: "lunch", label: "Mittagessen"), MealSlot(key: "dinner", label: "Abendessen")]
        familyList = [
            FamilyDetail(id: 1, name: "Familie Muster", role: .parent,
                         members: [
                            FamilyMember(userId: "ich", displayName: "Ich", role: .parent),
                            FamilyMember(userId: "anna", displayName: "Anna", role: .parent),
                            FamilyMember(userId: "ben", displayName: "Ben", role: .member),
                            FamilyMember(userId: "clara", displayName: "Clara", role: .member),
                         ],
                         meals: meals, timezone: "Europe/Berlin"),
            FamilyDetail(id: 2, name: "Wochenende bei Papa", role: .member,
                         members: [
                            FamilyMember(userId: "ich", displayName: "Ich", role: .member),
                            FamilyMember(userId: "papa", displayName: "Papa", role: .parent),
                         ],
                         meals: [MealSlot(key: "dinner", label: "Abendessen")], timezone: "Europe/Berlin"),
        ]
        let today = DayFormat.isoDay.string(from: Date())
        proposals[1] = [
            "\(today)|lunch": [
                Proposal(id: 1, title: "Spaghetti Bolognese", recipeId: "12", recipeUrl: nil, createdBy: "ben",
                         createdByName: "Ben", votes: 3, myVote: true, voters: ["Ben", "Clara", "Ich"], canDelete: true),
                Proposal(id: 2, title: "Gemüsecurry", recipeId: nil, recipeUrl: nil, createdBy: "anna",
                         createdByName: "Anna", votes: 1, myVote: false, voters: ["Anna"], canDelete: true),
            ],
            "\(today)|dinner": [
                Proposal(id: 3, title: "Pfannkuchen", recipeId: nil, recipeUrl: nil, createdBy: "clara",
                         createdByName: "Clara", votes: 2, myVote: false, voters: ["Clara", "Ben"], canDelete: true),
            ],
        ]
        decisions[1] = ["\(today)|dinner": Decision(proposalId: 3, title: "Pfannkuchen", recipeId: nil, recipeUrl: nil, decidedBy: "Anna")]
        lists[1] = ShoppingList(
            deadline: Calendar.current.date(byAdding: .day, value: 2, to: Date()),
            locked: false,
            items: [
                ShoppingItem(id: 10, name: "Milch", quantity: 1, unit: "l", haveQuantity: 0.5, note: nil, done: false, createdBy: "anna", updatedAt: Date()),
                ShoppingItem(id: 11, name: "Eier", quantity: 10, unit: nil, haveQuantity: nil, note: "Bio", done: false, createdBy: "ich", updatedAt: Date()),
                ShoppingItem(id: 12, name: "Brot", quantity: nil, unit: nil, haveQuantity: nil, note: nil, done: true, createdBy: "ben", updatedAt: Date()),
            ],
            suggestions: [
                IngredientSuggestion(id: 20, name: "Mehl", quantity: 250, unit: "g", raw: "250 g Mehl", recipeTitle: "Pfannkuchen", date: today, meal: "dinner"),
                IngredientSuggestion(id: 21, name: "Milch", quantity: 0.5, unit: "l", raw: "500 ml Milch", recipeTitle: "Pfannkuchen", date: today, meal: "dinner"),
            ])
        lists[2] = ShoppingList(deadline: nil, locked: false, items: [], suggestions: [])
    }

    private func newId() -> Int { nextId += 1; return nextId }

    func families() async throws -> [FamilySummary] {
        familyList.map { FamilySummary(id: $0.id, name: $0.name, role: $0.role) }
    }

    func family(_ familyId: Int) async throws -> FamilyDetail {
        guard let f = familyList.first(where: { $0.id == familyId }) else { throw APIError.notFound }
        return f
    }

    func plan(familyId: Int, week: ISOWeek) async throws -> WeekPlan {
        let fam = try await family(familyId)
        let cal = ISOWeek.calendar
        let monday = week.monday(calendar: cal)
        let days: [PlanDay] = (0..<7).map { offset in
            let date = DayFormat.isoDay.string(from: cal.date(byAdding: .day, value: offset, to: monday)!)
            let meals = fam.meals.map { slot in
                PlanMeal(key: slot.key, label: slot.label,
                         decision: decisions[familyId]?["\(date)|\(slot.key)"],
                         proposals: proposals[familyId]?["\(date)|\(slot.key)"] ?? [])
            }
            return PlanDay(date: date, meals: meals)
        }
        // Stichtag: Freitag 18:00 der Vorwoche
        let friday = cal.date(byAdding: .day, value: -3, to: monday)!
        let deadline = cal.date(bySettingHour: 18, minute: 0, second: 0, of: friday)
        let locked = !fam.isParent && (deadline.map { $0 < Date() } ?? false)
        return WeekPlan(week: week.description, deadline: deadline, locked: locked, days: days)
    }

    func addProposal(familyId: Int, _ new: NewProposal) async throws -> Proposal {
        let key = "\(new.date)|\(new.meal)"
        var list = proposals[familyId]?[key] ?? []
        if let idx = list.firstIndex(where: { $0.title.caseInsensitiveCompare(new.title) == .orderedSame }) {
            if !list[idx].myVote { list[idx].votes += 1; list[idx].myVote = true }
            proposals[familyId, default: [:]][key] = list
            return list[idx]
        }
        let p = Proposal(id: newId(), title: new.title, recipeId: new.recipeId, recipeUrl: nil, createdBy: me,
                         createdByName: "Ich", votes: 1, myVote: true, voters: ["Ich"], canDelete: true)
        list.append(p)
        proposals[familyId, default: [:]][key] = list
        return p
    }

    private func mutateProposal(_ familyId: Int, _ id: Int, _ change: (inout Proposal) -> Void) {
        guard var byKey = proposals[familyId] else { return }
        for (key, var list) in byKey {
            if let idx = list.firstIndex(where: { $0.id == id }) {
                change(&list[idx])
                byKey[key] = list
            }
        }
        proposals[familyId] = byKey
    }

    func deleteProposal(familyId: Int, proposalId: Int) async throws {
        guard var byKey = proposals[familyId] else { return }
        for (key, list) in byKey { byKey[key] = list.filter { $0.id != proposalId } }
        proposals[familyId] = byKey
    }

    func vote(familyId: Int, proposalId: Int) async throws {
        mutateProposal(familyId, proposalId) { if !$0.myVote { $0.myVote = true; $0.votes += 1 } }
    }

    func unvote(familyId: Int, proposalId: Int) async throws {
        mutateProposal(familyId, proposalId) { if $0.myVote { $0.myVote = false; $0.votes -= 1 } }
    }

    func decide(familyId: Int, date: String, meal: String, proposalId: Int) async throws {
        let key = "\(date)|\(meal)"
        guard let p = proposals[familyId]?[key]?.first(where: { $0.id == proposalId }) else { throw APIError.notFound }
        decisions[familyId, default: [:]][key] = Decision(proposalId: p.id, title: p.title, recipeId: p.recipeId, recipeUrl: nil, decidedBy: "Ich")
        if p.recipeId != nil {
            lists[familyId]?.suggestions.append(
                IngredientSuggestion(id: newId(), name: "Zutaten für \(p.title)", quantity: nil, unit: nil, raw: nil,
                                     recipeTitle: p.title, date: date, meal: meal))
        }
    }

    func undecide(familyId: Int, date: String, meal: String) async throws {
        decisions[familyId]?["\(date)|\(meal)"] = nil
        lists[familyId]?.suggestions.removeAll { $0.date == date && $0.meal == meal }
    }

    func searchRecipes(familyId: Int, query: String) async throws -> [Recipe] {
        let all = ["Spaghetti Bolognese", "Pfannkuchen", "Kartoffelsuppe", "Gemüsecurry", "Lasagne", "Fischstäbchen mit Kartoffelbrei"]
        return all.enumerated()
            .filter { query.isEmpty || $0.element.localizedCaseInsensitiveContains(query) }
            .map { Recipe(id: String($0.offset + 10), name: $0.element, url: nil) }
    }

    func shoppingList(familyId: Int) async throws -> ShoppingList {
        lists[familyId] ?? ShoppingList(deadline: nil, locked: false, items: [], suggestions: [])
    }

    func addItem(familyId: Int, _ d: ShoppingItemDraft) async throws -> ShoppingItem {
        if let clientId = d.clientId, let existing = clientIds[clientId] { return existing }
        let item = ShoppingItem(id: newId(), name: d.name ?? "", quantity: d.quantity, unit: d.unit,
                                haveQuantity: d.haveQuantity, note: d.note, done: d.done ?? false,
                                createdBy: me, updatedAt: Date())
        lists[familyId, default: ShoppingList(deadline: nil, locked: false, items: [], suggestions: [])].items.append(item)
        if let clientId = d.clientId { clientIds[clientId] = item }
        return item
    }
    private var clientIds: [String: ShoppingItem] = [:]

    func updateItem(familyId: Int, itemId: Int, _ d: ShoppingItemDraft) async throws -> ShoppingItem {
        guard var list = lists[familyId], let idx = list.items.firstIndex(where: { $0.id == itemId }) else { throw APIError.notFound }
        var item = list.items[idx]
        ShoppingItemDraft.apply(d, to: &item)
        item.updatedAt = Date()
        list.items[idx] = item
        lists[familyId] = list
        return item
    }

    func deleteItem(familyId: Int, itemId: Int) async throws {
        lists[familyId]?.items.removeAll { $0.id == itemId }
    }

    func clearDone(familyId: Int) async throws {
        lists[familyId]?.items.removeAll { $0.done }
    }

    func acceptSuggestion(familyId: Int, suggestionId: Int, haveQuantity: Double?) async throws -> ShoppingItem? {
        guard let s = lists[familyId]?.suggestions.first(where: { $0.id == suggestionId }) else { throw APIError.notFound }
        lists[familyId]?.suggestions.removeAll { $0.id == suggestionId }
        if let q = s.quantity, let have = haveQuantity, have >= q { return nil }
        return try await addItem(familyId: familyId, ShoppingItemDraft(name: s.name, quantity: s.quantity, unit: s.unit,
                                                                       haveQuantity: haveQuantity, note: s.recipeTitle.map { "für \($0)" }))
    }

    func dismissSuggestion(familyId: Int, suggestionId: Int) async throws {
        lists[familyId]?.suggestions.removeAll { $0.id == suggestionId }
    }

    func acceptAllSuggestions(familyId: Int) async throws {
        for s in lists[familyId]?.suggestions ?? [] {
            _ = try await acceptSuggestion(familyId: familyId, suggestionId: s.id, haveQuantity: nil)
        }
    }

    func setShoppingDeadline(familyId: Int, deadline: Date?) async throws {
        lists[familyId]?.deadline = deadline
    }
}

extension ShoppingItemDraft {
    /// Überträgt die gesetzten Felder auf einen Artikel (auch für Änderungen ohne Netz).
    static func apply(_ d: ShoppingItemDraft, to item: inout ShoppingItem) {
        if let v = d.name { item.name = v }
        if let v = d.quantity { item.quantity = v <= 0 ? nil : v }
        if let v = d.unit { item.unit = v.isEmpty ? nil : v }
        if let v = d.haveQuantity { item.haveQuantity = v <= 0 ? nil : v }
        if let v = d.note { item.note = v.isEmpty ? nil : v }
        if let v = d.done { item.done = v }
    }

    /// Fasst zwei Änderungen am selben Artikel zusammen (neuere Felder gewinnen).
    func merged(with newer: ShoppingItemDraft) -> ShoppingItemDraft {
        ShoppingItemDraft(name: newer.name ?? name, quantity: newer.quantity ?? quantity, unit: newer.unit ?? unit,
                          haveQuantity: newer.haveQuantity ?? haveQuantity, note: newer.note ?? note,
                          done: newer.done ?? done, clientId: newer.clientId ?? clientId)
    }
}
