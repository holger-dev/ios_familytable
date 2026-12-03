import XCTest
@testable import Familientisch

final class QuantityTests: XCTestCase {
    func testParsesLiterAndName() {
        let (q, rest) = Quantity.parseLeading("1 l Milch")
        XCTAssertEqual(q, Quantity(value: 1, unit: "l"))
        XCTAssertEqual(rest, "Milch")
    }

    func testParsesCommaDecimalWithoutSpace() {
        let (q, rest) = Quantity.parseLeading("1,5kg Mehl")
        XCTAssertEqual(q, Quantity(value: 1.5, unit: "kg"))
        XCTAssertEqual(rest, "Mehl")
    }

    func testParsesFractions() {
        XCTAssertEqual(Quantity.parseLeading("1/2 TL Salz").quantity, Quantity(value: 0.5, unit: "TL"))
        XCTAssertEqual(Quantity.parseLeading("½ Bund Petersilie").quantity, Quantity(value: 0.5, unit: "Bund"))
        XCTAssertEqual(Quantity.parseLeading("1 1/2 l Wasser").quantity, Quantity(value: 1.5, unit: "l"))
        XCTAssertEqual(Quantity.parseLeading("1½ l Wasser").quantity, Quantity(value: 1.5, unit: "l"))
    }

    func testUnknownWordBelongsToName() {
        let (q, rest) = Quantity.parseLeading("2 Eier")
        XCTAssertEqual(q, Quantity(value: 2))
        XCTAssertEqual(rest, "Eier")
    }

    func testNoNumber() {
        let (q, rest) = Quantity.parseLeading("Brot")
        XCTAssertNil(q)
        XCTAssertEqual(rest, "Brot")
    }

    func testFormatsGerman() {
        XCTAssertEqual(Quantity(value: 0.5, unit: "l").formatted, "0,5 l")
        XCTAssertEqual(Quantity(value: 2).formatted, "2")
        XCTAssertEqual(Quantity(value: 1.25, unit: "kg").formatted, "1,25 kg")
    }

    func testConversion() {
        XCTAssertEqual(Quantity(value: 500, unit: "ml").converted(to: "l")?.value, 0.5)
        XCTAssertNil(Quantity(value: 500, unit: "g").converted(to: "l"))
    }

    func testMissingQuantity() {
        let milk = ShoppingItem(id: 1, name: "Milch", quantity: 1, unit: "l", haveQuantity: 0.5,
                                note: nil, done: false, createdBy: nil, updatedAt: nil)
        XCTAssertEqual(milk.missingQuantity, 0.5)
        XCTAssertTrue(milk.isPartiallyAvailable)
        XCTAssertFalse(milk.isFullyAvailable)
    }
}
