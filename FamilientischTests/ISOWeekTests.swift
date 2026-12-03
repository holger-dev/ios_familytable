import XCTest
@testable import Familientisch

final class ISOWeekTests: XCTestCase {
    func testStringRoundTrip() {
        XCTAssertEqual(ISOWeek(string: "2026-W49")?.description, "2026-W49")
        XCTAssertNil(ISOWeek(string: "2026-49"))
    }

    func testYearBoundary() {
        // 31.12.2026 ist ein Donnerstag → KW 53 von 2026
        let w = ISOWeek(year: 2026, week: 53)
        XCTAssertEqual(w.next, ISOWeek(year: 2027, week: 1))
        XCTAssertEqual(ISOWeek(year: 2027, week: 1).previous, w)
    }

    func testMonday() {
        let monday = ISOWeek(year: 2026, week: 49).monday()
        XCTAssertEqual(DayFormat.isoDay.string(from: monday), "2026-11-30")
    }
}
