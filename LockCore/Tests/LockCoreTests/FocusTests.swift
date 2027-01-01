import XCTest
@testable import LockCore

final class FocusTests: XCTestCase {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }()
    func at(_ h: Int, _ m: Int = 0, day: Int = 15, month: Int = 7) -> Date { cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: h, minute: m))! }
    func make() throws -> (AppState, Lock, Lock, Lock) {
        var s = AppState(startedAt: at(0, day: 1))
        let a = Lock(name: "A", selection: Data(), waitSeconds: 1), limit = Lock(name: "B", selection: Data(), rule: .dailyLimit(minutes: 60), waitSeconds: 1)
        let off = Lock(name: "C", selection: Data(), enabled: false)
        for l in [a, limit, off] { try s.add(l, now: at(1)) }
        return (s, a, limit, off)
    }

    func testFocusShutsEverythingAndEndsByItself() throws {
        var (s, a, limit, off) = try make()
        let now = at(12)
        try s.startWait(a.id, purpose: .open, now: now - 10, calendar: cal)
        _ = try s.open(a.id, minutes: 15, intention: nil, now: now - 5, calendar: cal)
        XCTAssertFalse(s.shouldShield(a, now: now, calendar: cal))
        XCTAssertFalse(s.shouldShield(limit, now: now, calendar: cal))
        let end = try s.startFocus(minutes: 25, now: now)
        XCTAssertEqual(end, now + 1500)
        XCTAssertEqual(s.focusEnd(now: now), end)
        for t in [now, now + 60, end - 1] {
            XCTAssertTrue(s.shouldShield(a, now: t, calendar: cal), "cuts an open session short")
            XCTAssertTrue(s.shouldShield(limit, now: t, calendar: cal), "even under its limit")
            XCTAssertFalse(s.shouldShield(off, now: t, calendar: cal), "turned off means off")
        }
        XCTAssertNil(s.focusEnd(now: end))
        XCTAssertTrue(s.shouldShield(a, now: end, calendar: cal))
        XCTAssertFalse(s.shouldShield(limit, now: end, calendar: cal))
    }

    func testThereIsNoWayOutEarly() throws {
        var (s, a, _, _) = try make()
        let now = at(12)
        // An edit already unlocked beforehand doesn't help either.
        try s.startWait(a.id, purpose: .edit, now: now - 65, calendar: cal)
        try s.beginEdit(a.id, now: now - 5)
        XCTAssertTrue(s.canEdit(a.id, now: now))
        _ = try s.startFocus(minutes: 60, now: now)
        var disabled = a; disabled.enabled = false
        let t = now + 30
        for attempt in [{ (s: inout AppState) in try s.update(disabled, now: t) }, { try $0.delete(a.id, now: t) },
                        { try $0.startWait(a.id, purpose: .open, now: t, calendar: self.cal) }, { try $0.startWait(a.id, purpose: .edit, now: t, calendar: self.cal) },
                        { _ = try $0.open(a.id, minutes: 5, intention: nil, now: t, calendar: self.cal) }, { _ = try $0.startFocus(minutes: 5, now: t) }] as [(inout AppState) throws -> Void] {
            XCTAssertThrowsError(try attempt(&s)) { XCTAssertEqual($0 as? LockError, .focusing) }
        }
        s.finishFocus(now: t)
        XCTAssertNotNil(s.focusEnd(now: t), "an old callback can't end it")
        s.finishFocus(now: now + 3597)
        XCTAssertNil(s.focusEnd(now: now + 3597), "a callback a moment early can")
        XCTAssertFalse(s.canEdit(a.id, now: now + 3601))
        XCTAssertNoThrow(try s.startWait(a.id, purpose: .open, now: now + 3601, calendar: cal))
    }

    func testLengthIsLimitedAndNeedsALock() throws {
        var empty = AppState(startedAt: at(0))
        XCTAssertThrowsError(try empty.startFocus(minutes: 25, now: at(1))) { XCTAssertEqual($0 as? LockError, .nothingToFocus) }
        var (s, _, _, _) = try make()
        XCTAssertEqual(try s.startFocus(minutes: 9999, now: at(12)), at(16))
        XCTAssertEqual(try s.startFocus(minutes: -3, now: at(17)), at(17, 5))
        XCTAssertEqual(s.focusMinutes(days: 7, now: at(17, 2), calendar: cal), 242, "only what has passed")
        let copy = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(copy.focusEnd(now: at(17, 1)), at(17, 5))
    }

    func testStateFromEarlierBuildsStillLoads() throws {
        let (s, _, _, _) = try make()
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
        json["focusUntil"] = nil; json["focusLog"] = nil
        let old = try JSONDecoder().decode(AppState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.focusEnd(now: at(12)))
        XCTAssertEqual(old.locks.count, 3)
    }

    func testWeeklyReview() throws {
        var (s, a, _, _) = try make()
        XCTAssertNil(s.temptingHour(now: at(12), calendar: cal))
        for (day, tries) in [(3, 3), (10, 1), (15, 2)] {
            for i in 0..<tries {
                let t = at(21, i * 5, day: day)
                try s.startWait(a.id, purpose: .open, now: t, calendar: cal)
                _ = try s.open(a.id, minutes: 1, intention: nil, now: t + 2, calendar: cal)
            }
        }
        try s.startWait(a.id, purpose: .open, now: at(9, day: 14), calendar: cal)
        s.cancelWait(a.id, now: at(9, 1, day: 14))
        let now = at(23), days = s.lastDays(7, now: now, calendar: cal)
        XCTAssertEqual(days.map(\.opened), [0, 1, 0, 0, 0, 0, 2])
        XCTAssertEqual(days.map(\.walkedAway), [0, 0, 0, 0, 0, 1, 0])
        XCTAssertEqual(days.last?.day, at(0))
        XCTAssertEqual(s.opensChange(now: now, calendar: cal), 0)
        XCTAssertNil(s.opensChange(now: at(23, day: 10), calendar: cal), "not two weeks yet")
        XCTAssertEqual(s.temptingHour(now: now, calendar: cal), 21)
    }

    func testRemindersSkipTodayOnceDoneAndKeepTheirTime() {
        let evening = 19 * 60
        XCTAssertEqual(Reminder.dates(minuteOfDay: evening, goalMet: false, now: at(12), calendar: cal).first, at(19))
        XCTAssertEqual(Reminder.dates(minuteOfDay: evening, goalMet: true, now: at(12), calendar: cal).first, at(19, day: 16))
        XCTAssertEqual(Reminder.dates(minuteOfDay: evening, goalMet: false, now: at(20), calendar: cal).first, at(19, day: 16))
        let overClockChange = Reminder.dates(minuteOfDay: evening, goalMet: false, now: at(12, day: 30, month: 10), calendar: cal)
        XCTAssertEqual(overClockChange.count, 7)
        XCTAssertTrue(overClockChange.allSatisfy { cal.component(.hour, from: $0) == 19 })
    }
}
