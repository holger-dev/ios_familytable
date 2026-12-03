import XCTest
@testable import Familytable

final class ShoppingMergeTests: XCTestCase {
    private func item(_ id: Int, _ name: String, _ q: Double? = nil, _ unit: String? = nil, have: Double? = nil, done: Bool = false) -> ShoppingItem {
        ShoppingItem(id: id, name: name, quantity: q, unit: unit, haveQuantity: have, note: nil, done: done, createdBy: nil, updatedAt: nil)
    }

    func testMilkExampleFromScreenshot() throws {
        let steps = ShoppingMerge.plan([
            item(1, "milch"),
            item(2, "Milch", 150, "ml", have: 75),
            item(3, "Milch", 2, "l", have: 1.5),
            item(4, "Brot"),
        ])
        let step = try XCTUnwrap(steps.first)
        XCTAssertEqual(steps.count, 1)
        XCTAssertEqual(step.keep, 2)
        XCTAssertEqual(Set(step.remove), [1, 3])
        XCTAssertEqual(step.draft.unit, "l")
        XCTAssertEqual(step.draft.quantity!, 2.15, accuracy: 0.0001)
        XCTAssertEqual(step.draft.haveQuantity!, 1.575, accuracy: 0.0001)
    }

    func testNoQuantityDuplicatesKeepOldest() throws {
        let step = try XCTUnwrap(ShoppingMerge.plan([item(5, "Eier"), item(9, "eier")]).first)
        XCTAssertEqual(step.keep, 5)
        XCTAssertEqual(step.remove, [9])
        XCTAssertNil(step.draft.quantity)
    }

    func testIncompatibleUnitsAreLeftAlone() {
        XCTAssertTrue(ShoppingMerge.plan([item(1, "Milch", 2, nil), item(2, "Milch", 1, "l")]).isEmpty)
    }

    func testDoneItemsAreNotMerged() {
        XCTAssertTrue(ShoppingMerge.plan([item(1, "Milch", 1, "l"), item(2, "Milch", 1, "l", done: true)]).isEmpty)
    }

    func testSameUnitSums() {
        let s = ShoppingMerge.sum([Quantity(value: 600, unit: "g"), Quantity(value: 500, unit: "g")])
        XCTAssertEqual(s, Quantity(value: 1.1, unit: "kg"))
    }
}
