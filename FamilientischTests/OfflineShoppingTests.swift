import XCTest
@testable import Familientisch

final class OfflineShoppingTests: XCTestCase {
    private func item(_ id: Int, _ name: String, done: Bool = false) -> ShoppingItem {
        ShoppingItem(id: id, name: name, quantity: nil, unit: nil, haveQuantity: nil, note: nil,
                     done: done, createdBy: nil, updatedAt: nil)
    }

    func testCreateThenUpdateIsMergedIntoCreate() {
        var s = OfflineShoppingState()
        let t = s.makeTempId()
        s.enqueue(.create(tempId: t, draft: ShoppingItemDraft(name: "Milch", quantity: 1, unit: "l", clientId: "a")))
        s.enqueue(.update(itemId: t, draft: ShoppingItemDraft(haveQuantity: 0.5)))
        XCTAssertEqual(s.pending.count, 1)
        let visible = s.visible.items.first
        XCTAssertEqual(visible?.haveQuantity, 0.5)
        XCTAssertEqual(visible?.missingQuantity, 0.5)
    }

    func testDeletingUnsyncedItemDropsEverything() {
        var s = OfflineShoppingState()
        let t = s.makeTempId()
        s.enqueue(.create(tempId: t, draft: ShoppingItemDraft(name: "Brot", clientId: "b")))
        s.enqueue(.delete(itemId: t))
        XCTAssertTrue(s.pending.isEmpty)
        XCTAssertTrue(s.visible.items.isEmpty)
    }

    func testUpdatesOnServerItemAreCoalesced() {
        var s = OfflineShoppingState(server: ShoppingList(deadline: nil, locked: false, items: [item(5, "Eier")], suggestions: []))
        s.enqueue(.update(itemId: 5, draft: ShoppingItemDraft(done: true)))
        s.enqueue(.update(itemId: 5, draft: ShoppingItemDraft(note: "Bio")))
        XCTAssertEqual(s.pending.count, 1)
        XCTAssertEqual(s.visible.items.first?.done, true)
        XCTAssertEqual(s.visible.items.first?.note, "Bio")
    }

    func testResolveTempIdRewritesLaterOps() {
        var s = OfflineShoppingState(server: ShoppingList(deadline: nil, locked: false, items: [],
            suggestions: [IngredientSuggestion(id: 9, name: "Mehl", quantity: 250, unit: "g", raw: nil, recipeTitle: "Pfannkuchen", date: nil, meal: nil)]))
        let t = s.makeTempId()
        s.enqueue(.acceptSuggestion(suggestionId: 9, tempId: t, haveQuantity: 100))
        s.enqueue(.update(itemId: t, draft: ShoppingItemDraft(done: true)))
        XCTAssertEqual(s.visible.items.first?.missingQuantity, 150)
        XCTAssertTrue(s.visible.suggestions.isEmpty)

        s.pending.removeFirst()
        s.resolve(tempId: t, to: 77)
        XCTAssertEqual(s.pending, [.update(itemId: 77, draft: ShoppingItemDraft(done: true))])
    }

    func testClearDone() {
        var s = OfflineShoppingState(server: ShoppingList(deadline: nil, locked: false,
            items: [item(1, "A", done: true), item(2, "B")], suggestions: []))
        s.enqueue(.clearDone)
        XCTAssertEqual(s.visible.items.map(\.id), [2])
    }
}

@MainActor
final class ShoppingStoreTests: XCTestCase {
    func testSyncWithDemoServer() async {
        let api = LocalAPIClient(mode: .demo)
        let store = ShoppingStore(familyId: Int.random(in: 100_000...999_999), api: api)
        store.addParsing("1 l Milch")
        XCTAssertEqual(store.openItems.first?.quantity, 1)
        XCTAssertTrue(store.openItems.first!.id < 0)
        await store.sync()
        XCTAssertEqual(store.pendingCount, 0)
        XCTAssertTrue(store.openItems.first!.id > 0)

        store.setHave(store.openItems.first!, 0.5)
        await store.sync()
        XCTAssertEqual(store.openItems.first?.missingQuantity, 0.5)

        store.setHave(store.openItems.first!, 1)
        await store.sync()
        XCTAssertTrue(store.openItems.isEmpty)
        XCTAssertEqual(store.doneItems.count, 1)
    }
}
