import XCTest
@testable import LockCore

final class FriendStatsTests: XCTestCase {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }()

    func testEveryNumberSurvivesTheTrip() {
        for s in [FriendStats(day: 2553, opened: 3, walkedAway: 7, opensLeft: 12, badges: 21, courses: 68, lessons: 340),
                  FriendStats(day: 1, opened: 0, walkedAway: 0, opensLeft: 0, badges: 0, courses: 0, lessons: 0),
                  FriendStats(day: 32767, opened: 255, walkedAway: 255, opensLeft: 511, badges: 63, courses: 127, lessons: 511)] {
            XCTAssertGreaterThan(s.packed, 0)
            XCTAssertEqual(FriendStats(packed: s.packed), s)
        }
    }
    func testHugeNumbersStopAtTheirLimit() {
        let s = FriendStats(packed: FriendStats(day: 2553, opened: 9999, walkedAway: -4, opensLeft: 2400, badges: 5, courses: 1, lessons: 100_000).packed)
        XCTAssertEqual(s, FriendStats(day: 2553, opened: 255, walkedAway: 0, opensLeft: 511, badges: 5, courses: 1, lessons: 511))
    }
    func testJunkIsRefused() {
        for n in [0, -1, 5, Int.min, Int.max] { XCTAssertNil(FriendStats(packed: n), "\(n)") }
    }
    func testDaysFollowTheLocalCalendar() {
        func at(_ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: h, minute: min))! }
        XCTAssertEqual(FriendStats.day(at(3, 8, 0), calendar: cal), FriendStats.day(at(3, 8, 23, 59), calendar: cal), "clocks change this day")
        XCTAssertEqual(FriendStats.day(at(3, 9, 0), calendar: cal), FriendStats.day(at(3, 8, 23, 59), calendar: cal) + 1)
        let sent = FriendStats(day: FriendStats.day(at(6, 1, 9), calendar: cal), opened: 1, walkedAway: 0, opensLeft: 0, badges: 0, courses: 0, lessons: 0)
        XCTAssertEqual(sent.age(now: at(6, 1, 22), calendar: cal), 0)
        XCTAssertEqual(sent.age(now: at(6, 3, 1), calendar: cal), 2)
        XCTAssertEqual(sent.age(now: at(5, 31, 23), calendar: cal), 0, "they are already in tomorrow")
    }
    func testCountsComeFromTheRealState() throws {
        let now = cal.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 12))!
        var state = AppState(startedAt: now - 86400)
        let a = Lock(name: "A", selection: Data(), waitSeconds: 1), off = Lock(name: "B", selection: Data(), enabled: false)
        try state.add(a, now: now - 3600); try state.add(off, now: now - 3600)
        try state.startWait(a.id, purpose: .open, now: now, calendar: cal)
        _ = try state.open(a.id, minutes: 5, intention: nil, now: now + 2, calendar: cal)
        try state.startWait(a.id, purpose: .open, now: now + 600, calendar: cal)
        state.cancelWait(a.id, now: now + 601)
        let s = FriendStats(state: state, learn: LearnState(), now: now + 700, calendar: cal)
        XCTAssertEqual([s.opened, s.walkedAway, s.opensLeft, s.badges, s.courses, s.lessons], [1, 1, 2, 0, 0, 0])
    }
}
