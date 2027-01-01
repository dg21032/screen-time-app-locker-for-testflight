import XCTest
@testable import LockCore

final class LockCoreTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }()
    // Wednesday 2026-07-15
    func at(_ h: Int, _ m: Int = 0, day: Int = 15) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 7, day: day, hour: h, minute: m))!
    }
    func make(_ rule: Rule = .always, wait: Int = 60, opens: Int = 3) throws -> (AppState, Lock) {
        var s = AppState(startedAt: at(0))
        let l = Lock(name: "Social", selection: Data([1]), rule: rule, waitSeconds: wait, opensPerDay: opens)
        try s.add(l, now: at(1))
        return (s, l)
    }

    func testOpenRequiresFullWaitThenRelocks() throws {
        var (s, l) = try make(wait: 600)
        let t = at(12)
        XCTAssertThrowsError(try s.open(l.id, minutes: 5, intention: nil, now: t, calendar: cal))
        try s.startWait(l.id, purpose: .open, now: t, calendar: cal)
        XCTAssertThrowsError(try s.open(l.id, minutes: 5, intention: nil, now: t + 599, calendar: cal))
        XCTAssertTrue(s.shouldShield(l, now: t + 601, calendar: cal))
        let until = try s.open(l.id, minutes: 5, intention: "x", now: t + 600, calendar: cal)
        XCTAssertEqual(until, t + 900)
        XCTAssertFalse(s.shouldShield(l, now: t + 899, calendar: cal))
        XCTAssertTrue(s.shouldShield(l, now: t + 900, calendar: cal))
    }
    func testRepeatedTapsDoNotRestartWait() throws {
        var (s, l) = try make()
        let a = try s.startWait(l.id, purpose: .open, now: at(12), calendar: cal)
        XCTAssertEqual(a, try s.startWait(l.id, purpose: .open, now: at(12) + 30, calendar: cal))
    }
    func testFinishedWaitExpires() throws {
        var (s, l) = try make()
        try s.startWait(l.id, purpose: .open, now: at(12), calendar: cal)
        XCTAssertThrowsError(try s.open(l.id, minutes: 5, intention: nil, now: at(13), calendar: cal))
        XCTAssertEqual(s.status(l, now: at(13), calendar: cal), .locked)
    }
    func testLeavingCancelsEveryWait() throws {
        var (s, l) = try make()
        let other = Lock(name: "B", selection: Data())
        try s.add(other, now: at(1))
        try s.startWait(l.id, purpose: .open, now: at(12), calendar: cal)
        try s.startWait(other.id, purpose: .edit, now: at(12), calendar: cal)
        s.cancelAllWaits(now: at(12) + 30)
        XCTAssertThrowsError(try s.open(l.id, minutes: 5, intention: nil, now: at(12, 1), calendar: cal))
        XCTAssertThrowsError(try s.beginEdit(other.id, now: at(12, 1)))
        XCTAssertEqual(s.events.map(\.kind), [.resisted])
    }
    func testLocksCoveringOneAppShareTheLongestWait() throws {
        var (s, l) = try make(wait: 60)
        let slow = Lock(name: "B", selection: Data(), waitSeconds: 600)
        try s.add(slow, now: at(1))
        let r = try s.startWaits([l.id, slow.id], purpose: .open, now: at(12), calendar: cal)
        XCTAssertEqual(r.readyAt, at(12, 10))
        XCTAssertThrowsError(try s.open(l.id, minutes: 5, intention: nil, now: at(12, 9), calendar: cal))
        XCTAssertNoThrow(try s.open(l.id, minutes: 5, intention: nil, now: at(12, 10), calendar: cal))
        XCTAssertNoThrow(try s.open(slow.id, minutes: 5, intention: nil, now: at(12, 10), calendar: cal))
    }
    func testRouteIsUsedOnceAndExpires() throws {
        var (s, l) = try make()
        s.route = Route(lockIDs: [l.id, UUID()], link: "x://", at: at(12))
        XCTAssertEqual(s.takeRoute(now: at(12, 1))?.lockIDs, [l.id])
        XCTAssertNil(s.takeRoute(now: at(12, 1)))
        s.route = Route(lockIDs: [l.id], link: nil, at: at(12))
        XCTAssertNil(s.takeRoute(now: at(12, 30)))
        XCTAssertNil(s.route)
    }
    func testReadsStateSavedByTheFirstBuild() throws {
        let (s, l) = try make()
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
        json["routeLockID"] = l.id.uuidString
        let old = try JSONSerialization.data(withJSONObject: json)
        XCTAssertEqual(try JSONDecoder().decode(AppState.self, from: old).locks, [l])
    }
    func testSessionIsCapped() throws {
        var (s, l) = try make()
        try s.startWait(l.id, purpose: .open, now: at(12), calendar: cal)
        XCTAssertEqual(try s.open(l.id, minutes: 500, intention: nil, now: at(12, 1), calendar: cal), at(12, 16))
    }
    func testDailyOpensResetNextDay() throws {
        var (s, l) = try make(opens: 1)
        try s.startWait(l.id, purpose: .open, now: at(12), calendar: cal)
        _ = try s.open(l.id, minutes: 1, intention: nil, now: at(12, 1), calendar: cal)
        XCTAssertThrowsError(try s.startWait(l.id, purpose: .open, now: at(14), calendar: cal)) { XCTAssertEqual($0 as? LockError, .noOpensLeft) }
        XCTAssertNoThrow(try s.startWait(l.id, purpose: .edit, now: at(14), calendar: cal))
        XCTAssertNoThrow(try s.startWait(l.id, purpose: .open, now: at(14, day: 16), calendar: cal))
    }
    func testEditingNeedsItsOwnWait() throws {
        var (s, l) = try make()
        XCTAssertThrowsError(try s.delete(l.id, now: at(12)))
        l.waitSeconds = 1
        XCTAssertThrowsError(try s.update(l, now: at(12)))
        try s.startWait(l.id, purpose: .open, now: at(12), calendar: cal)
        XCTAssertThrowsError(try s.beginEdit(l.id, now: at(12, 2)))
        try s.startWait(l.id, purpose: .edit, now: at(12, 2), calendar: cal)
        XCTAssertThrowsError(try s.beginEdit(l.id, now: at(12, 2)))
        try s.beginEdit(l.id, now: at(12, 3))
        XCTAssertTrue(s.shouldShield(l, now: at(12, 3), calendar: cal))
        XCTAssertNoThrow(try s.update(l, now: at(12, 4)))
        XCTAssertThrowsError(try s.delete(l.id, now: at(12, 5)))
        try s.startWait(l.id, purpose: .edit, now: at(12, 6), calendar: cal)
        try s.beginEdit(l.id, now: at(12, 7))
        XCTAssertNoThrow(try s.delete(l.id, now: at(12, 7)))
    }
    func testDailyLimit() throws {
        var (s, l) = try make(.dailyLimit(minutes: 30))
        XCTAssertEqual(s.status(l, now: at(12), calendar: cal), .idle)
        s.limitReached(l.id, now: at(12), calendar: cal)
        XCTAssertTrue(s.shouldShield(l, now: at(23, 59), calendar: cal))
        XCTAssertFalse(s.shouldShield(l, now: at(0, 0, day: 16), calendar: cal))
    }
    func testWindows() {
        let day = LockWindow(startMinute: 540, endMinute: 1020, weekdays: [4])
        XCTAssertFalse(day.contains(at(8, 59), calendar: cal)); XCTAssertTrue(day.contains(at(9), calendar: cal))
        XCTAssertFalse(day.contains(at(17), calendar: cal)); XCTAssertFalse(day.contains(at(12, day: 16), calendar: cal))
        let night = LockWindow(startMinute: 1320, endMinute: 360, weekdays: [4])
        XCTAssertTrue(night.contains(at(23), calendar: cal)); XCTAssertTrue(night.contains(at(5, day: 16), calendar: cal))
        XCTAssertFalse(night.contains(at(5), calendar: cal)); XCTAssertFalse(night.contains(at(6, day: 16), calendar: cal))
        XCTAssertEqual(night.lengthMinutes, 480)
    }
    func testWindowValidationAndCap() throws {
        var s = AppState(startedAt: at(0))
        func l(_ a: Int, _ b: Int) -> Lock { Lock(name: "", selection: Data(), rule: .schedule(LockWindow(startMinute: a, endMinute: b, weekdays: [1]))) }
        XCTAssertThrowsError(try s.add(l(0, 10), now: at(1)))
        for i in 0..<8 { try s.add(l(i, 100), now: at(1)) }
        XCTAssertNoThrow(try s.add(l(0, 100), now: at(1)))
        XCTAssertThrowsError(try s.add(l(9, 100), now: at(1)))
    }
    func testWalkingAwayIsLogged() throws {
        var (s, l) = try make()
        try s.startWait(l.id, purpose: .open, now: at(12), calendar: cal)
        s.cancelWait(l.id, now: at(12))
        XCTAssertEqual(s.events.map(\.kind), [.resisted])
        XCTAssertEqual(s.opensLeft(l, now: at(12), calendar: cal), 3, "walking away doesn't use an open")
    }
    func testLocksWithoutALimitGetThreeOpens() throws {
        // Shape saved by build 8, when the limit was optional.
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"A","selection":"","rule":{"always":{}},"waitSeconds":45,"maxSessionMinutes":5,"enabled":true"#
        XCTAssertEqual(try JSONDecoder().decode(Lock.self, from: Data((old + "}").utf8)).opensPerDay, 3)
        XCTAssertEqual(try JSONDecoder().decode(Lock.self, from: Data((old + #","dailyOpens":7}"#).utf8)).opensPerDay, 7)
        XCTAssertEqual(Lock(name: "", selection: Data()).opensPerDay, 3)
        var (s, l) = try make()
        for i in 0..<3 {
            try s.startWait(l.id, purpose: .open, now: at(12 + i), calendar: cal)
            _ = try s.open(l.id, minutes: 1, intention: nil, now: at(12 + i, 1), calendar: cal)
        }
        XCTAssertThrowsError(try s.startWait(l.id, purpose: .open, now: at(16), calendar: cal))
    }
    func testSessionsEndOnAWholeMinute() throws {
        for seconds in [0.0, 1, 37, 59.9] {
            var (s, l) = try make()
            try s.startWait(l.id, purpose: .open, now: at(12) + seconds, calendar: cal)
            let end = try s.open(l.id, minutes: 5, intention: nil, now: at(12, 1) + seconds, calendar: cal)
            XCTAssertEqual(end, seconds == 0 ? at(12, 6) : at(12, 7), "never shorter than asked")
            XCTAssertEqual(s.expire(now: end).count, 1, "an alarm that ignores seconds comes at the right moment")
        }
    }
    func testAnyAlarmShutsOnlyWhatIsDue() throws {
        var (s, l) = try make()
        let other = Lock(name: "Other", selection: Data([2]), waitSeconds: 60)
        try s.add(other, now: at(1))
        for id in [l.id, other.id] { try s.startWait(id, purpose: .open, now: at(12), calendar: cal) }
        let end = try s.open(l.id, minutes: 5, intention: nil, now: at(12, 1), calendar: cal)
        let later = try s.open(other.id, minutes: 10, intention: nil, now: at(12, 1), calendar: cal)
        XCTAssertEqual(s.openSessions(now: end - 1), [l.id: end, other.id: later])
        XCTAssertTrue(s.expire(now: end - 40).isEmpty, "an early alarm changes nothing")
        XCTAssertTrue(s.isUnlocked(l.id, now: end - 40))
        XCTAssertEqual(s.expire(now: end + 60), [l.id: end], "the next one shuts it")
        XCTAssertTrue(s.shouldShield(l, now: end + 60, calendar: cal)); XCTAssertFalse(s.shouldShield(other, now: end + 60, calendar: cal))
        XCTAssertTrue(s.expire(now: end + 61).isEmpty)
        XCTAssertEqual(s.openSessions(now: end + 61), [other.id: later])
        XCTAssertEqual(s.expire(now: later - 3), [other.id: later]); XCTAssertTrue(s.shouldShield(other, now: later - 3, calendar: cal))
    }
    func testRaisingOpensTakesAWaitEveryTime() throws {
        var (s, l) = try make(opens: 1)
        l = Lock(id: l.id, name: "Social", selection: Data([1]), waitSeconds: 60, opensPerDay: 50)
        XCTAssertThrowsError(try s.update(l, now: at(1) + 1), "not even right after creating it")
        try s.startWait(l.id, purpose: .edit, now: at(12), calendar: cal)
        XCTAssertThrowsError(try s.beginEdit(l.id, now: at(12) + 59))
        try s.beginEdit(l.id, now: at(12) + 60)
        XCTAssertNoThrow(try s.update(l, now: at(12, 2)))
        XCTAssertThrowsError(try s.update(l, now: at(12, 2)), "one wait, one change")
        XCTAssertThrowsError(try s.delete(l.id, now: at(12, 2)))
    }
    func testChangingALockWithoutATimerTakesTenSeconds() throws {
        var s = AppState(startedAt: at(0))
        let l = Lock(name: "M", selection: Data(), waitSeconds: 90, task: .math(level: .easy, count: 1))
        try s.add(l, now: at(1))
        XCTAssertEqual(try s.startWait(l.id, purpose: .edit, now: at(12), calendar: cal).stages, [.timer(seconds: 10)])
        XCTAssertThrowsError(try s.completeStage([l.id], now: at(12) + 9))
        XCTAssertThrowsError(try s.beginEdit(l.id, now: at(12) + 9))
        XCTAssertTrue(try s.completeStage([l.id], now: at(12, 2)))
        XCTAssertNoThrow(try s.beginEdit(l.id, now: at(12, 2)))
        s.cancelWait(l.id, now: at(12, 3))
        XCTAssertEqual(try s.startWait(l.id, purpose: .open, now: at(12, 3), calendar: cal).stages, [.math(level: .easy, count: 1)])
    }
    func testChangingATimerLockTakesAsLongAsItsTimer() throws {
        for seconds in [5, 15, 600] {
            var (s, l) = try make(wait: seconds)
            XCTAssertEqual(try s.startWait(l.id, purpose: .edit, now: at(12), calendar: cal).stages, [.timer(seconds: seconds)])
            XCTAssertThrowsError(try s.beginEdit(l.id, now: at(12) + Double(seconds) - 1))
            XCTAssertNoThrow(try s.beginEdit(l.id, now: at(12) + Double(seconds)))
            // A new timer counts from the next change on.
            try s.update(Lock(id: l.id, name: "Social", selection: Data(), task: .timer(seconds: 20)), now: at(12) + Double(seconds))
            XCTAssertEqual(try s.startWait(l.id, purpose: .edit, now: at(13), calendar: cal).stages, [.timer(seconds: 20)])
        }
    }
    func testFileRoundTripRollbackAndCorruption() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = StateFile(directory: dir)
        try f.update { try $0.add(Lock(name: "A", selection: Data()), now: at(1)) }
        XCTAssertThrowsError(try f.update { s in s.startedAt = .distantPast; throw LockError.notReady })
        XCTAssertEqual(try f.read().locks.count, 1); XCTAssertGreaterThan(try f.read().startedAt, .distantPast)
        try Data("junk".utf8).write(to: f.url)
        XCTAssertThrowsError(try f.update { $0.startedAt = Date() })
        XCTAssertEqual(try Data(contentsOf: f.url), Data("junk".utf8))
    }
}
