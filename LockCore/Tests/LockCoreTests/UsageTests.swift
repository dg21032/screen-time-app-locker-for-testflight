import XCTest
@testable import LockCore

final class UsageTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }
    private func at(_ day: Int, _ hour: Int = 12) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))! }

    func testDaysAreAddedUpAndGapsStayEmpty() {
        let t = UsageTotals([.init(day: at(3, 0), seconds: 3600), .init(day: at(3, 23), seconds: 600), .init(day: at(5), seconds: 1800), .init(day: at(1, 1), seconds: 999)],
                            last: 4, now: at(5, 20), calendar: cal)
        XCTAssertEqual(t.days.map(\.seconds), [0, 4200, 0, 1800])
        XCTAssertEqual(t.today, 1800)
        XCTAssertEqual(t.total, 6000)
        XCTAssertEqual(t.average, 4200, "not today, and not days without data")
    }
    func testNothingToAverageOnTheFirstDay() {
        XCTAssertNil(UsageTotals([.init(day: at(5), seconds: 60)], last: 7, now: at(5), calendar: cal).average)
        XCTAssertEqual(UsageTotals([], last: 7, now: at(2), calendar: cal).days.count, 7, "across a change of the clocks")
    }
    func testTimesRead() {
        for (s, text) in [(0, "0m"), (20, "<1m"), (60, "1m"), (3599, "59m"), (3600, "1h"), (15120, "4h 12m"), (-5, "0m")] as [(Double, String)] {
            XCTAssertEqual(hoursAndMinutes(s), text)
        }
    }
}
