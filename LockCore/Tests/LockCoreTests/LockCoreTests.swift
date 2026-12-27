import XCTest
@testable import LockCore

final class LockCoreTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }()
    // Wednesday 2026-07-15
    func at(_ h: Int, _ m: Int = 0, day: Int = 15) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 7, day: day, hour: h, minute: m))!
    }
    func make(_ rule: Rule = .always, wait: Int = 60, opens: Int? = nil) throws -> (AppState, Lock) {
        var s = AppState(startedAt: at(0))
        let l = Lock(name: "Social", selection: Data([1]), rule: rule, waitSeconds: wait, dailyOpens: opens)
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
        XCTAssertEqual(r?.readyAt, at(12, 10))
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
        l.waitSeconds = 0
        XCTAssertThrowsError(try s.update(l, now: at(12)))
        try s.startWait(l.id, purpose: .open, now: at(12), calendar: cal)
        XCTAssertThrowsError(try s.beginEdit(l.id, now: at(12, 2)))
        try s.startWait(l.id, purpose: .edit, now: at(12, 2), calendar: cal)
        XCTAssertThrowsError(try s.beginEdit(l.id, now: at(12, 2)))
        try s.beginEdit(l.id, now: at(12, 3))
        XCTAssertTrue(s.shouldShield(l, now: at(12, 3), calendar: cal))
        XCTAssertNoThrow(try s.update(l, now: at(12, 4)))
        XCTAssertNoThrow(try s.delete(l.id, now: at(12, 5)))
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
    func testStreakAndResist() throws {
        var (s, l) = try make()
        s.dailyGoal = 0
        try s.startWait(l.id, purpose: .open, now: at(12), calendar: cal)
        s.cancelWait(l.id, now: at(12))
        XCTAssertEqual(s.events.map(\.kind), [.resisted])
        XCTAssertEqual(s.streak(now: at(12, day: 17), calendar: cal), 3)
        try s.startWait(l.id, purpose: .open, now: at(13, day: 16), calendar: cal)
        _ = try s.open(l.id, minutes: 1, intention: nil, now: at(13, 1, day: 16), calendar: cal)
        XCTAssertEqual(s.streak(now: at(12, day: 17), calendar: cal), 1)
    }
    func testFileRoundTripRollbackAndCorruption() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = StateFile(directory: dir)
        try f.update { try $0.add(Lock(name: "A", selection: Data()), now: at(1)) }
        XCTAssertThrowsError(try f.update { s in s.dailyGoal = 99; throw LockError.notReady })
        XCTAssertEqual(try f.read().locks.count, 1); XCTAssertEqual(try f.read().dailyGoal, 5)
        try Data("junk".utf8).write(to: f.url)
        XCTAssertThrowsError(try f.update { $0.dailyGoal = 1 })
        XCTAssertEqual(try Data(contentsOf: f.url), Data("junk".utf8))
    }
}
