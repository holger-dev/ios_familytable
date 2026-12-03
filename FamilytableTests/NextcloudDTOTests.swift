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
}
