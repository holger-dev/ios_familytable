import Foundation

/// Antworten der Nextcloud-App, so wie sie in nc_familytable/docs/API.md stehen,
/// und ihre Umwandlung in die Modelle der App.
/// Mahlzeiten sind auf dem Server Indizes (0, 1, …), in der App Strings ("0", "1", …).
enum NC {
    struct Person: Decodable { let uid: String?; let displayName: String? }

    struct Family: Decodable {
        let id: Int
        let name: String
        let isParent: Bool
        let meals: [String]?
        let timezone: String?
        let members: [Member]?
        let shoppingDay: ShoppingDay?
        let nextShopping: Date?
        let groupId: String?

        struct Member: Decodable {
            let uid: String
            let displayName: String?
            let isParent: Bool
            let isOwner: Bool?
            let nickname: String?
        }

        var summary: FamilySummary {
            FamilySummary(id: id, name: name, role: isParent ? .parent : .member)
        }

        var detail: FamilyDetail {
            FamilyDetail(
                id: id, name: name, role: isParent ? .parent : .member,
                members: (members ?? []).map {
                    FamilyMember(userId: $0.uid, displayName: $0.displayName ?? $0.uid, role: $0.isParent ? .parent : .member,
                                 isOwner: $0.isOwner, nickname: $0.nickname)
                },
                meals: (meals ?? []).enumerated().map { MealSlot(key: String($0.offset), label: $0.element) },
                timezone: timezone, shoppingDay: shoppingDay, nextShopping: nextShopping,
                groupId: groupId)
        }
    }

    struct Plan: Decodable {
        let week: String
        let voteDeadline: Date?
        let canEdit: Bool
        let days: [Day]
        let phase: PlanPhase?
        let stats: PlanStats?
        let shoppingSync: PlanSyncState?

        struct Day: Decodable {
            let date: String
            let meals: [Meal]
        }

        struct Meal: Decodable {
            let index: Int
            let name: String
            let decision: Decision?
            let proposals: [Proposal]
        }

        struct Decision: Decodable {
            let title: String
            let recipeId: String?
            let recipeUrl: URL?
            let proposalId: Int?
            let decidedBy: String?
            let decidedByDisplayName: String?
            let onShoppingList: Bool?
        }

        var model: WeekPlan {
            WeekPlan(week: week, deadline: voteDeadline, locked: !canEdit, days: days.map { day in
                PlanDay(date: day.date, meals: day.meals.map { meal in
                    PlanMeal(
                        key: String(meal.index), label: meal.name,
                        decision: meal.decision.map {
                            Familytable.Decision(proposalId: $0.proposalId, title: $0.title, recipeId: $0.recipeId,
                                     recipeUrl: $0.recipeUrl, decidedBy: $0.decidedByDisplayName ?? $0.decidedBy,
                                     onShoppingList: $0.onShoppingList)
                        },
                        proposals: meal.proposals.map(\.model))
                })
            }, phase: phase, stats: stats, shoppingSync: shoppingSync)
        }
    }

    struct Proposal: Decodable {
        let id: Int
        let title: String
        let recipeId: String?
        let recipeUrl: URL?
        let createdBy: String?
        let createdByDisplayName: String?
        let votes: Int?
        let voters: [Person]?
        let myVote: Bool?
        let canDelete: Bool?

        var model: Familytable.Proposal {
            Familytable.Proposal(
                id: id, title: title, recipeId: recipeId, recipeUrl: recipeUrl,
                createdBy: createdBy ?? "", createdByName: createdByDisplayName,
                votes: votes ?? 0, myVote: myVote ?? false,
                voters: voters?.compactMap { $0.displayName ?? $0.uid }, canDelete: canDelete ?? false,
                voterIds: voters?.compactMap(\.uid))
        }
    }

    /// POST /proposals liefert entweder den Vorschlag oder `{proposal, merged}`.
    struct ProposalResponse: Decodable {
        let proposal: Proposal

        init(from decoder: Decoder) throws {
            struct Wrapped: Decodable { let proposal: Proposal }
            if let wrapped = try? Wrapped(from: decoder) {
                proposal = wrapped.proposal
            } else {
                proposal = try Proposal(from: decoder)
            }
        }
    }

    struct Item: Decodable {
        let id: Int
        let name: String
        let quantity: Double?
        let unit: String?
        let haveQuantity: Double?
        let note: String?
        let done: Bool
        let source: String?
        let createdBy: String?
        let createdAt: Date?
        let doneAt: Date?
        let icon: String?
        let fromPlan: Bool?
        let decisionId: Int?

        var item: ShoppingItem {
            ShoppingItem(id: id, name: name, quantity: quantity, unit: unit, haveQuantity: haveQuantity,
                         note: note, done: done, createdBy: createdBy, updatedAt: doneAt ?? createdAt,
                         icon: (icon?.isEmpty ?? true) ? nil : icon,
                         fromPlan: fromPlan ?? (decisionId != nil), source: source)
        }

        var suggestion: IngredientSuggestion {
            IngredientSuggestion(id: id, name: name, quantity: quantity, unit: unit, raw: nil,
                                 recipeTitle: source, date: nil, meal: nil)
        }
    }

    struct Shopping: Decodable {
        let deadline: Date?
        let canAdd: Bool
        let items: [Item]
        let suggestions: [Item]
        let planSync: PlanSyncState?

        var model: ShoppingList {
            ShoppingList(deadline: deadline, locked: !canAdd, items: items.map(\.item),
                         suggestions: suggestions.map(\.suggestion), planSync: planSync)
        }
    }

    /// GET /shopping/usage
    struct Usage: Decodable {
        let name: String
        let count: Int
        let lastUsed: Date?
        let quantity: Double?
        let unit: String?

        var entry: ItemUsage.Entry {
            ItemUsage.Entry(name: name, count: count, lastUsed: lastUsed ?? .distantPast, quantity: quantity, unit: unit)
        }
    }

    struct SyncResponse: Decodable {
        let added: Int?
        let removed: Int?
        let dishes: Int?
    }

    struct AcceptResponse: Decodable {
        let item: Item?
        let removed: Bool?
    }
}

/// PATCH-Body mit ausdrücklichem `null` zum Löschen eines Werts.
/// Die App nutzt intern 0 bzw. "" für „leeren“ (siehe ShoppingItemDraft.apply).
struct NCItemPatch: Encodable {
    let draft: ShoppingItemDraft
    var isCreate = false

    private enum Keys: String, CodingKey { case name, quantity, unit, haveQuantity, note, done, parse, clientId }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        if let v = draft.name { try c.encode(v, forKey: .name) }
        try encodeNumber(draft.quantity, .quantity, &c)
        try encodeText(draft.unit, .unit, &c)
        try encodeNumber(draft.haveQuantity, .haveQuantity, &c)
        try encodeText(draft.note, .note, &c)
        if let v = draft.done { try c.encode(v, forKey: .done) }
        // Die App hat „1 l Milch“ schon zerlegt
        if isCreate && draft.quantity != nil { try c.encode(false, forKey: .parse) }
        // Gegen doppelte Artikel, wenn die Offline-Warteschlange eine Anlage wiederholt
        if isCreate, let id = draft.clientId { try c.encode(String(id.prefix(64)), forKey: .clientId) }
    }

    private func encodeNumber(_ v: Double?, _ key: Keys, _ c: inout KeyedEncodingContainer<Keys>) throws {
        guard let v else { return }
        if v <= 0 {
            if !isCreate { try c.encodeNil(forKey: key) }
        } else {
            try c.encode(v, forKey: key)
        }
    }

    private func encodeText(_ v: String?, _ key: Keys, _ c: inout KeyedEncodingContainer<Keys>) throws {
        guard let v else { return }
        let t = v.trimmingCharacters(in: .whitespaces)
        if t.isEmpty {
            if !isCreate { try c.encodeNil(forKey: key) }
        } else {
            try c.encode(t, forKey: key)
        }
    }
}
