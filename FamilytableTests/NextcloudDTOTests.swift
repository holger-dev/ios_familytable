import XCTest
@testable import Familytable

/// Beispiele aus nc_familytable/docs/API.md
final class NextcloudDTOTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try NextcloudAPIClient.decoder.decode(T.self, from: Data(json.utf8))
    }

    func testPlan() throws {
        let json = """
        {"week":"2026-W50","year":2026,"weekNumber":50,"start":"2026-12-07","end":"2026-12-13",
         "previousWeek":"2026-W49","nextWeek":"2026-W51","currentWeek":"2026-W49",
         "voteDeadline":"2026-12-04T18:00:00+01:00","votingOpen":true,"canEdit":false,"canDecide":false,
         "days":[{"date":"2026-12-07","weekday":"Montag","weekdayShort":"Mo","isToday":false,
           "meals":[{"index":1,"name":"Abendessen",
             "decision":{"id":4,"date":"2026-12-07","meal":1,"title":"Pfannkuchen","recipeId":"86",
               "recipeUrl":"https://cloud.example.org/index.php/apps/cookbook/#/recipe/86","proposalId":2,
               "decidedBy":"mama","decidedByDisplayName":"Mama","decidedAt":1796283468},
             "proposals":[{"id":1,"title":"Pizza","recipeId":null,"recipeUrl":null,"createdBy":"kind",
               "createdByDisplayName":"Kind","createdAt":1796283461,"votes":2,
               "voters":[{"uid":"kind","displayName":"Kind"},{"uid":"papa","displayName":"Papa"}],
               "myVote":false,"isLeader":true,"canDelete":true}]}]}]}
        """
        let plan = try decode(NC.Plan.self, json).model
        XCTAssertEqual(plan.week, "2026-W50")
        XCTAssertTrue(plan.locked)
        XCTAssertNotNil(plan.deadline)
        let meal = try XCTUnwrap(plan.days.first?.meals.first)
        XCTAssertEqual(meal.key, "1")
        XCTAssertEqual(meal.label, "Abendessen")
        XCTAssertEqual(meal.decision?.title, "Pfannkuchen")
        XCTAssertEqual(meal.decision?.decidedBy, "Mama")
        XCTAssertEqual(meal.proposals.first?.voters, ["Kind", "Papa"])
        XCTAssertEqual(meal.proposals.first?.votes, 2)
    }

    func testShopping() throws {
        let json = """
        {"deadline":null,"open":true,"canAdd":true,"canSetDeadline":false,
         "items":[{"id":1,"name":"Milch","quantity":1,"unit":"l","haveQuantity":0.5,"openQuantity":0.5,
           "note":null,"status":"open","done":false,"source":"Pfannkuchen · Mo 07.12.","decisionId":1,
           "createdBy":"mama","createdByDisplayName":"Mama","createdAt":1796283468,"doneBy":null,"doneAt":null,
           "canDelete":false,"display":{"open":"0,5 l","quantity":"1 l","have":"0,5 l"}}],
         "suggestions":[{"id":2,"name":"Mehl","quantity":250,"unit":"g","haveQuantity":null,"openQuantity":250,
           "note":null,"status":"suggested","done":false,"source":"Pfannkuchen · Mo 07.12.",
           "createdBy":"mama","createdAt":1796283468}],
         "counts":{"open":1,"done":0,"suggestions":1,"badge":2}}
        """
        let list = try decode(NC.Shopping.self, json).model
        XCTAssertFalse(list.locked)
        XCTAssertEqual(list.items.first?.missingQuantity, 0.5)
        XCTAssertEqual(list.suggestions.first?.recipeTitle, "Pfannkuchen · Mo 07.12.")
    }

    func testFamily() throws {
        let json = """
        {"id":1,"name":"Familie Heidkamp","groupId":"familie","ownerUid":"mama","isParent":true,"isOwner":false,
         "meals":["Mittagessen","Abendessen"],"voteDeadline":{"weekday":5,"time":"18:00"},"timezone":"Europe/Berlin",
         "shoppingDeadline":null,"shoppingOpen":true,"counts":{"open":2,"done":1,"suggestions":5,"badge":7},
         "members":[{"uid":"mama","displayName":"Mama","isParent":true,"isOwner":true}]}
        """
        let family = try decode(NC.Family.self, json).detail
        XCTAssertTrue(family.isParent)
        XCTAssertEqual(family.meals.map(\.key), ["0", "1"])
        XCTAssertEqual(family.members.first?.displayName, "Mama")
    }

    func testPhaseSyncAndShoppingDay() throws {
        let plan = try decode(NC.Plan.self, """
        {"week":"2026-W50","voteDeadline":null,"canEdit":true,"days":[],"phase":"deciding",
         "stats":{"slots":14,"decided":5,"undecidedWithLeader":3},
         "shoppingSync":{"pending":true,"newDishes":2,"removedDishes":0}}
        """).model
        XCTAssertEqual(plan.effectivePhase, .deciding)
        XCTAssertEqual(plan.effectiveStats.undecidedWithLeader, 3)
        XCTAssertEqual(plan.shoppingSync?.newDishes, 2)

        let family = try decode(NC.Family.self, """
        {"id":1,"name":"F","isParent":true,"meals":["Abendessen"],
         "shoppingDay":{"weekday":6,"time":"10:00"},"nextShopping":"2026-12-05T10:00:00+01:00"}
        """).detail
        XCTAssertEqual(family.shoppingDay?.label, "Samstag, 10:00 Uhr")
        XCTAssertNotNil(family.nextShopping)

        let list = try decode(NC.Shopping.self, """
        {"deadline":null,"canAdd":true,"suggestions":[],"planSync":{"pending":false,"newDishes":0,"removedDishes":0},
         "items":[{"id":1,"name":"Mehl","status":"open","done":false,"source":"Pfannkuchen · Mo 07.12.","decisionId":3},
                  {"id":2,"name":"Brot","status":"open","done":false,"decisionId":null}]}
        """).model
        XCTAssertEqual(list.items.map { $0.fromPlan == true }, [true, false])
        XCTAssertEqual(list.planSync?.pending, false)
    }

    func testOnShoppingListAndMerged() throws {
        let plan = try decode(NC.Plan.self, """
        {"week":"2026-W50","voteDeadline":null,"canEdit":true,"days":[{"date":"2026-12-07","meals":[
          {"index":0,"name":"Mittag","proposals":[],"decision":{"title":"Pfannkuchen","onShoppingList":false}}]}]}
        """).model
        XCTAssertEqual(plan.days.first?.meals.first?.decision?.onShoppingList, false)
        let merged = try decode(NC.AcceptResponse.self, #"{"item":{"id":5,"name":"Milch","done":false,"status":"open"},"merged":true}"#)
        XCTAssertEqual(merged.item?.id, 5)
    }

    func testMembersOwnerAndGroup() throws {
        let f = try decode(NC.Family.self, """
        {"id":1,"name":"F","isParent":true,"groupId":null,
         "members":[{"uid":"mama","displayName":"Mama","isParent":true,"isOwner":true},
                    {"uid":"kind","displayName":"Kind","isParent":false,"isOwner":false}]}
        """).detail
        XCTAssertNil(f.groupId)
        XCTAssertEqual(f.members.map { $0.isOwner == true }, [true, false])
        let g = try decode(NC.Family.self, """
        {"id":2,"name":"G","isParent":true,"display":{"enabled":true,"hasPin":true,"readonly":false,"url":null},
         "members":[{"uid":"ben","displayName":"Ben","isParent":false,"nickname":"🦊 Fuchs"}]}
        """).detail
        XCTAssertEqual(g.members.first?.shownName, "🦊 Fuchs (Ben)")
        let users = try decode([UserMatch].self, #"[{"uid":"oma","displayName":"Oma Gerda"}]"#)
        XCTAssertEqual(users.first?.displayName, "Oma Gerda")
    }

    func testShoppingDayNextDate() throws {
        // Do, 03.12.2026 12:00 → nächster Samstag 10:00 ist der 05.12.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 12))!
        let next = try XCTUnwrap(ShoppingDay(weekday: 6, time: "10:00").next(from: now, calendar: cal))
        let c = cal.dateComponents([.day, .hour, .weekday], from: next)
        XCTAssertEqual(c.day, 5)
        XCTAssertEqual(c.hour, 10)
        XCTAssertEqual(c.weekday, 7)
    }

    func testAcceptWithoutItem() throws {
        let r = try decode(NC.AcceptResponse.self, #"{"item":null,"removed":true}"#)
        XCTAssertNil(r.item)
    }

    func testPatchSendsNullToClear() throws {
        let data = try JSONEncoder().encode(NCItemPatch(draft: ShoppingItemDraft(haveQuantity: 0, done: true)))
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertTrue(obj?["haveQuantity"] is NSNull)
        XCTAssertEqual(obj?["done"] as? Bool, true)
        XCTAssertNil(obj?["quantity"])
    }

    func testCreateDoesNotSendNulls() throws {
        let draft = ShoppingItemDraft(name: "Milch", quantity: 1, unit: "l", clientId: "x")
        let data = try JSONEncoder().encode(NCItemPatch(draft: draft, isCreate: true))
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(obj?["parse"] as? Bool, false)
        XCTAssertEqual(obj?["clientId"] as? String, "x")
        XCTAssertNil(obj?["note"])
    }
}

@MainActor
final class LocalModeTests: XCTestCase {
    func testDemoPlanUsesMealIndexKeys() async throws {
        let api = LocalAPIClient(mode: .demo)
        let plan = try await api.plan(familyId: 1, week: .current)
        XCTAssertEqual(plan.days.first?.meals.map(\.key), ["0", "1"])
        XCTAssertTrue(api.hasCookbook)
    }

    func testDecideLeadersAndSyncKeepsOwnItems() async throws {
        let api = LocalAPIClient(mode: .demo)
        // Eigener Artikel bleibt
        _ = try await api.addItem(familyId: 1, ShoppingItemDraft(name: "Schokolade"))
        let decided = try await api.decideLeaders(familyId: 1, week: .current)
        XCTAssertGreaterThan(decided, 0)
        let plan = try await api.plan(familyId: 1, week: .current)
        XCTAssertEqual(plan.effectiveStats.undecidedWithLeader, 0)

        let result = try await api.syncShoppingWithPlan(familyId: 1, week: nil)
        let list = try await api.shoppingList(familyId: 1)
        XCTAssertEqual(list.planSync?.pending, false)
        XCTAssertEqual(result.added > 0, result.dishes > 0)
        XCTAssertTrue(list.items.contains { $0.name == "Schokolade" })

        // Zweiter Abgleich ändert nichts
        let again = try await api.syncShoppingWithPlan(familyId: 1, week: nil)
        XCTAssertEqual(again.added, 0)
        XCTAssertEqual(again.removed, 0)
    }

    func testUndecideRemovesPlanItemsButNotDone() async throws {
        let api = LocalAPIClient(mode: .demo)
        let today = DayFormat.isoDay.string(from: Date())
        // Pfannkuchen (heute Abend) ist schon abgeglichen: Mehl annehmen, dann Festlegung aufheben
        let before = try await api.shoppingList(familyId: 1)
        let mehl = try XCTUnwrap(before.suggestions.first { $0.name == "Mehl" })
        let accepted = try await api.acceptSuggestion(familyId: 1, suggestionId: mehl.id, haveQuantity: nil)
        let item = try XCTUnwrap(accepted)
        XCTAssertEqual(item.fromPlan, true)
        try await api.undecide(familyId: 1, date: today, meal: "1")
        let pending = try await api.shoppingList(familyId: 1)
        XCTAssertEqual(pending.planSync?.removedDishes, 1)
        let r = try await api.syncShoppingWithPlan(familyId: 1, week: nil)
        XCTAssertGreaterThan(r.removed, 0)
        let list = try await api.shoppingList(familyId: 1)
        XCTAssertFalse(list.items.contains { $0.id == item.id })
        XCTAssertTrue(list.items.contains { $0.name == "Brot" })   // erledigt, bleibt
    }

    func testVoteAsMember() async throws {
        let api = LocalAPIClient(mode: .demo)
        let today = DayFormat.isoDay.string(from: Date())
        func gemuesecurry() async throws -> Proposal {
            let plan = try await api.plan(familyId: 1, week: .current)
            let meal = try XCTUnwrap(plan.days.first { $0.date == today }?.meals.first { $0.key == "0" })
            return try XCTUnwrap(meal.proposals.first { $0.title == "Gemüsecurry" })
        }
        let before = try await gemuesecurry()
        XCTAssertEqual(before.voterIds, ["anna"])
        try await api.vote(familyId: 1, proposalId: 2, as: "ben")
        let after = try await gemuesecurry()
        XCTAssertEqual(after.votes, 2)
        XCTAssertEqual(after.voterIds, ["anna", "ben"])
        XCTAssertFalse(after.myVote)
        try await api.unvote(familyId: 1, proposalId: 2, as: "anna")
        let last = try await gemuesecurry()
        XCTAssertEqual(last.voterIds, ["ben"])
    }

    func testLocalModeHasNoPhaseWithoutProposals() {
        let plan = WeekPlan(week: ISOWeek.current.description, deadline: nil, locked: false, days: [])
        XCTAssertEqual(plan.effectivePhase, .voting)
    }

    func testSyncMessage() {
        XCTAssertEqual(ShoppingStore.message(for: ShoppingSyncResult(added: 3, removed: 0, dishes: 1)),
                       "3 Zutaten vorgeschlagen (1 Gericht).")
        XCTAssertEqual(ShoppingStore.message(for: ShoppingSyncResult(added: 0, removed: 0, dishes: 0)),
                       "Die Liste passt schon zum Plan.")
    }
}
