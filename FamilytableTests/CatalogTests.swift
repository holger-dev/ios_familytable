import XCTest
@testable import Familytable

final class CatalogTests: XCTestCase {
    func testCatalogLoads() {
        XCTAssertGreaterThan(ItemCatalog.items.count, 150)
        XCTAssertEqual(Set(ItemCatalog.items.map(\.name)).count, ItemCatalog.items.count, "Namen doppelt")
    }

    func testMatchFindsVariants() {
        XCTAssertEqual(ItemCatalog.match("Milch")?.name, "Milch")
        XCTAssertEqual(ItemCatalog.match("milch")?.name, "Milch")
        XCTAssertEqual(ItemCatalog.match("Bio-Milch")?.name, "Milch")
        XCTAssertEqual(ItemCatalog.match("Tomate")?.name, "Tomaten")
        XCTAssertEqual(ItemCatalog.match("Klopapier")?.name, "Toilettenpapier")
        XCTAssertEqual(ItemCatalog.match("Vollkornbrot")?.name, "Brot")
        XCTAssertNil(ItemCatalog.match("Xylophon"))
    }

    func testSearchPrefersPrefix() {
        let names = ItemCatalog.search("mil").map(\.name)
        XCTAssertEqual(names.first, "Milch")
        XCTAssertTrue(ItemCatalog.search("käs").map(\.name).contains("Käse"))
        XCTAssertTrue(ItemCatalog.search("kase").map(\.name).contains("Käse"), "ohne Umlaut")
    }

    func testUsageRanksFrequentAndRecent() {
        var usage = ItemUsage()
        let old = Date().addingTimeInterval(-90 * 86_400)
        for _ in 0..<5 { usage.record(name: "Kekse", quantity: nil, unit: nil, at: old) }
        for _ in 0..<3 { usage.record(name: "Milch", quantity: 1, unit: "l") }
        XCTAssertEqual(usage.top(1).first?.name, "Milch")
        XCTAssertEqual(usage.entries["milch"]?.quantity, 1)
    }

    func testPicksUseLearnedAmountAndSkipListed() {
        var usage = ItemUsage()
        usage.record(name: "Milch", quantity: 2, unit: "l")
        usage.record(name: "Milch", quantity: 2, unit: "l")
        let picks = QuickPicker.picks(for: "mil", usage: usage)
        XCTAssertEqual(picks.first?.name, "Milch")
        XCTAssertEqual(picks.first?.amountText, "2 l")
        XCTAssertTrue(picks.first?.isFrequent ?? false)

        let without = QuickPicker.picks(for: "mil", usage: usage, excluding: ["milch"])
        XCTAssertFalse(without.contains { $0.name == "Milch" })
    }

    func testMergeRemoteUsage() {
        var usage = ItemUsage()
        usage.record(name: "Milch", quantity: 1, unit: "l", at: Date().addingTimeInterval(-86_400))
        usage.merge([ItemUsage.Entry(name: "Milch", count: 7, lastUsed: Date(), quantity: 2, unit: "l"),
                     ItemUsage.Entry(name: "Kaffee", count: 3, lastUsed: Date(), quantity: nil, unit: nil)])
        XCTAssertEqual(usage.entries["milch"]?.count, 7)
        XCTAssertEqual(usage.entries["milch"]?.quantity, 2)
        XCTAssertNotNil(usage.entries["kaffee"])
    }

    func testPicksTakeTypedQuantity() {
        let picks = QuickPicker.picks(for: "3 Bananen", usage: ItemUsage())
        XCTAssertEqual(picks.first?.name, "Bananen")
        XCTAssertEqual(picks.first?.quantity, 3)
    }

    func testEmptyQueryShowsStarters() {
        let picks = QuickPicker.picks(for: "", usage: ItemUsage())
        XCTAssertEqual(picks.first?.name, "Milch")
        XCTAssertGreaterThanOrEqual(picks.count, 10)
    }
}

@MainActor
final class QuickAddTests: XCTestCase {
    func testAddingSameItemTwiceDoesNotDuplicate() async {
        let store = ShoppingStore(familyId: Int.random(in: 100_000...999_999), api: LocalAPIClient(mode: .demo))
        await store.sync()
        let before = store.openItems.count
        store.addParsing("Gurke")
        store.addParsing("gurke")
        XCTAssertEqual(store.openItems.count, before + 1)
        XCTAssertNotNil(store.usage.entries["gurke"])
    }

    func testPickReopensDoneItem() async {
        let store = ShoppingStore(familyId: 1, api: LocalAPIClient(mode: .demo))
        await store.sync()
        // In der Demo ist „Brot“ erledigt
        let pick = QuickPick(name: "Brot", emoji: "🍞", category: .bakery, quantity: nil, unit: nil, isFrequent: false)
        store.add(pick)
        XCTAssertTrue(store.openItems.contains { $0.name == "Brot" })
        XCTAssertFalse(store.doneItems.contains { $0.name == "Brot" })
    }
}
