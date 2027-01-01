import XCTest
@testable import LockCore

final class TrackTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }()
    // The clocks go back on November 1, 2026.
    func day(_ d: Int, _ h: Int = 12) -> Date { cal.date(from: DateComponents(year: 2026, month: 10, day: d, hour: h))! }
    func sum(_ s: AppState, _ now: Date) -> [Int] {
        let t = AppState.summary(of: s.trackDays(now: now, calendar: cal)); return [t.current, t.best, t.total]
    }
    func make(_ rule: Rule = .always, opens: Int = 3) throws -> (AppState, Lock) {
        var s = AppState(startedAt: day(1))
        let l = Lock(name: "Social", selection: Data([1]), rule: rule, waitSeconds: 10, opensPerDay: opens)
        try s.add(l, now: day(1))
        return (s, l)
    }
    func allowEdit(_ s: inout AppState, _ l: Lock, _ now: Date) throws {
        try s.startWait(l.id, purpose: .edit, now: now - 20, calendar: cal)
        try s.beginEdit(l.id, now: now)
    }
    func edit(_ s: inout AppState, _ l: Lock, _ now: Date, fewer: Bool = false) throws {
        try allowEdit(&s, l, now); try s.update(l, fewerApps: fewer, now: now)
    }
    func open(_ s: inout AppState, _ l: Lock, _ now: Date) throws {
        try s.startWait(l.id, purpose: .open, now: now - 20, calendar: cal)
        _ = try s.open(l.id, minutes: 1, intention: nil, now: now, calendar: cal)
    }

    func testDaysAddUpByThemselves() throws {
        XCTAssertEqual(sum(AppState(startedAt: day(1)), day(5)), [0, 0, 0], "nothing is locked yet")
        let (s, _) = try make()
        XCTAssertEqual(sum(s, day(1)), [1, 1, 1])
        XCTAssertEqual(sum(s, day(2, 0)), [2, 2, 2])
        XCTAssertEqual(sum(s, day(40, 23)), [40, 40, 40], "across the clock change")
    }
    func testOrdinaryOpensAndStricterChangesKeepTheRun() throws {
        var (s, l) = try make()
        for h in [9, 10, 11] { try open(&s, l, day(3, h)) } // all of that day's opens
        l.maxSessionMinutes = 5; try edit(&s, l, day(4))
        l = Lock(id: l.id, name: "Social", selection: Data([1]), waitSeconds: 10, maxSessionMinutes: 5, opensPerDay: 1); try edit(&s, l, day(5))
        l.task = .math(level: .easy, count: 2); try edit(&s, l, day(6))
        XCTAssertEqual(sum(s, day(7)), [7, 7, 7])
    }
    func testEachWayOfEasingOffEndsTheRunForThatDay() throws {
        let window = LockWindow(startMinute: 540, endMinute: 1020, weekdays: [2, 3]), shorter = LockWindow(startMinute: 540, endMinute: 900, weekdays: [2, 3])
        let cases: [(Rule, TrackMark.Kind, (Lock) -> Lock, Bool)] = [
            (.always, .moreOpens, { Lock(id: $0.id, name: "Social", selection: Data(), waitSeconds: 10, opensPerDay: 4) }, false),
            (.always, .moreTime, { var l = $0; l.maxSessionMinutes = 16; return l }, false),
            (.always, .fewerApps, { $0 }, true),
            (.always, .looserRule, { var l = $0; l.rule = .dailyLimit(minutes: 10); return l }, false),
            (.dailyLimit(minutes: 30), .looserRule, { var l = $0; l.rule = .dailyLimit(minutes: 31); return l }, false),
            (.schedule(window), .looserRule, { var l = $0; l.rule = .schedule(shorter); return l }, false)]
        for (rule, kind, change, fewer) in cases {
            var (s, l) = try make(rule)
            try edit(&s, change(l), day(5), fewer: fewer)
            XCTAssertEqual(s.trackDays(now: day(5), calendar: cal).last?.slips.map(\.kind), [kind])
            XCTAssertEqual(s.trackMarks.last?.lock, "Social")
            XCTAssertEqual(sum(s, day(5)), [0, 4, 4], "\(kind)")
            XCTAssertEqual(sum(s, day(7)), [2, 4, 6], "starts again the next day")
        }
    }
    func testOpeningPastADailyLimitIsASlip() throws {
        var (s, l) = try make(.dailyLimit(minutes: 30))
        s.limitReached(l.id, now: day(4, 10), calendar: cal)
        XCTAssertEqual(sum(s, day(4)), [4, 4, 4], "reaching it is fine")
        try s.startWait(l.id, purpose: .open, now: day(4, 11), calendar: cal)
        s.cancelWait(l.id, now: day(4, 11) + 5)
        XCTAssertEqual(sum(s, day(4)), [4, 4, 4], "so is walking away")
        try open(&s, l, day(4))
        XCTAssertEqual(sum(s, day(4)), [0, 3, 3])
    }
    func testDaysWithoutALockDontCount() throws {
        var (s, l) = try make()
        l.enabled = false; try edit(&s, l, day(3))
        XCTAssertEqual(sum(s, day(6)), [0, 2, 2])
        XCTAssertEqual(s.trackDays(now: day(6), calendar: cal).map(\.counts), [true, true, true, false, false, false])
        try allowEdit(&s, l, day(7)); try s.delete(l.id, now: day(7))
        XCTAssertEqual(s.trackMarks.map(\.kind), [.started, .turnedOff, .stopped], "deleting one that's off changes nothing")
        let new = Lock(name: "New", selection: Data(), waitSeconds: 10); try s.add(new, now: day(8))
        XCTAssertEqual(sum(s, day(10)), [3, 3, 5])
        try allowEdit(&s, new, day(11)); try s.delete(new.id, now: day(11))
        XCTAssertEqual(sum(s, day(12)), [0, 3, 5])
        XCTAssertEqual(s.trackMarks.suffix(2).map(\.kind), [.deleted, .stopped])
    }
    func testScreenTimeAccess() throws {
        var (s, _) = try make()
        s.track(now: day(3)); XCTAssertEqual(s.trackMarks.count, 1)
        s.track(accessOff: true, now: day(4)); s.track(accessOff: true, now: day(5))
        XCTAssertEqual(s.trackMarks.map(\.kind), [.started, .accessOff, .stopped])
        s.track(now: day(6))
        XCTAssertEqual(sum(s, day(7)), [2, 3, 5])
    }
    func testLocksFromEarlierBuildsStartCountingNow() throws {
        let (s, _) = try make()
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
        XCTAssertNotNil(json.removeValue(forKey: "trackLog"))
        var old = try JSONDecoder().decode(AppState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(sum(old, day(9)), [0, 0, 0])
        old.track(now: day(9))
        XCTAssertEqual(sum(old, day(10)), [2, 2, 2])
        XCTAssertEqual(sum(try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(old)), day(10)), [2, 2, 2])
    }
    func testTheLogStaysSmall() throws {
        var (s, l) = try make()
        for i in 0..<600 { l.maxSessionMinutes = 16 + i; try edit(&s, l, day(1) + Double(i) * 3600) }
        XCTAssertEqual(s.trackMarks.count, AppState.maxMarks)
        XCTAssertEqual(s.trackMarks.first?.kind, .started)
        XCTAssertEqual(sum(s, day(1) + 599 * 3600 + 3 * 86400)[0], 3)
    }
}
