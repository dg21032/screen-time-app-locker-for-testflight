import XCTest
@testable import LockCore

/// Stands in for iOS's Screen Time alarms, bad habits included, and runs the same code that a real callback does.
private final class FakeIOS: AlarmCenter {
    struct Habits {
        /// Alarms come at the start of their minute, whatever their seconds.
        var ignoresSeconds = false
        var late: (String, AlarmEvent) -> TimeInterval = { _, _ in 0 }
        var skips: (String, AlarmEvent) -> Bool = { _, _ in false }
        var twice = false
        var inUse = true
    }
    private struct Call { let at: Date, name: String, event: AlarmEvent, set: Int }

    let file: StateFile
    var habits = Habits(), now: Date
    /// When each lock shut, and what shut it.
    private(set) var shut: [(id: UUID, at: Date, due: Date, by: String)] = []
    private(set) var calls = 0, most = 0
    private var alarms: [String: (alarm: Alarm, set: Int)] = [:], queue: [Call] = [], sets = 0
    static var calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }()
    var sessions: Sessions { Sessions(file: file, center: self, calendar: Self.calendar) }

    init(now: Date) {
        self.now = now
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sessions-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = StateFile(directory: folder)
    }
    deinit { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }

    // MARK: What iOS does

    var running: Set<String> { checkFileIsFree(); return Set(alarms.keys) }
    func stop(_ names: [String]) { checkFileIsFree(); for n in names { alarms[n] = nil } }
    /// iOS can take seconds to answer and may wake the background part meanwhile, which needs the file. Holding it froze the app in build 20.
    private func checkFileIsFree() {
        XCTAssertTrue(isFree(file), "the saved locks are held while waiting for iOS")
    }
    func start(_ alarm: Alarm) throws {
        checkFileIsFree()
        XCTAssertGreaterThanOrEqual(alarm.end.timeIntervalSince(alarm.start), 15 * 60, "iOS refuses shorter intervals")
        // Only what iOS is told counts: an interval already running starts at once, and any other waits for its time to come round.
        let cal = Self.calendar, at = { (d: Date, from: Date, way: Calendar.SearchDirection) in
            cal.nextDate(after: from, matching: Alarm.parts(d, cal), matchingPolicy: .nextTime, direction: way)!
        }
        let end = at(alarm.end, now, .forward), start = at(alarm.start, end, .backward)
        XCTAssertEqual(end.timeIntervalSince(alarm.end), 0, accuracy: 60, "\(alarm.name) would end at the wrong time")
        sets += 1
        alarms[alarm.name] = (alarm, sets)
        most = max(most, alarms.count)
        func call(_ at: Date, _ event: AlarmEvent) {
            guard !habits.skips(alarm.name, event) else { return }
            let time = habits.ignoresSeconds && event != .used ? Date(timeIntervalSinceReferenceDate: (at.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60) : at
            for _ in 0..<(habits.twice ? 2 : 1) { queue.append(Call(at: max(time, now) + habits.late(alarm.name, event), name: alarm.name, event: event, set: sets)) }
        }
        call(start, .started)
        call(end - Double(alarm.warning * 60), .warned)
        call(end, .ended)
        if habits.inUse { for m in alarm.uses.flatMap(\.minutes) where now + Double(m * 60) < end { call(now + Double(m * 60), .used) } }
    }

    func run(until end: Date) throws {
        while let next = queue.enumerated().filter({ $0.element.at <= end }).min(by: { $0.element.at < $1.element.at }) {
            queue.remove(at: next.offset)
            let call = next.element
            now = max(now, call.at)
            // iOS drops the calls of an alarm that was stopped or set again.
            guard alarms[call.name]?.set == call.set else { continue }
            calls += 1
            XCTAssertLessThan(calls, 5000, "alarms keep setting each other"); if calls >= 5000 { return }
            for (id, due) in try sessions.alarm(call.name, call.event, now: now).shut { shut.append((id, now, due, "\(call.name.prefix(6)) \(call.event)")) }
        }
        now = max(now, end)
    }

    // MARK: What someone does

    func addLock(_ rule: Rule = .always) throws -> UUID {
        let lock = Lock(name: "App", selection: Data([1]), rule: rule, waitSeconds: 1, maxSessionMinutes: 60, opensPerDay: 50)
        try file.update { try $0.add(lock, now: now) }
        return lock.id
    }
    @discardableResult func open(_ ids: [UUID], _ minutes: Int) throws -> Date {
        try file.update { _ = try $0.startWaits(ids, purpose: .open, now: now, calendar: Self.calendar) }
        now += 1
        return try sessions.open(ids, minutes: minutes, intention: nil, now: now).openSessions(now: now)[ids[0]]!
    }
    func isOpen(_ id: UUID) throws -> Bool {
        let state = try file.read()
        return !state.shouldShield(state.locks.first { $0.id == id }!, now: now, calendar: Self.calendar)
    }
    /// What covers the app: the shield only changes when Holdfast's code runs, so this is what someone really sees.
    func shutAt(_ id: UUID) -> Date? { shut.last { $0.id == id }?.at }
}

private func isFree(_ file: StateFile) -> Bool {
    let fd = open(file.url.path + ".lock", O_CREAT | O_RDWR, 0o600)
    defer { close(fd) }
    return flock(fd, LOCK_EX | LOCK_NB) == 0
}

/// The whole way from opening an app to being locked out of it again, with the real rules, the real file and a fake iOS.
final class SessionTests: XCTestCase {
    private let noon = FakeIOS.calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12))!

    func testLocksOnTimeWhateverTheSecond() throws {
        for ignoresSeconds in [false, true] {
            for second in stride(from: 0, to: 60, by: 7) {
                for minutes in [1, 5, 10, 15, 16, 60] {
                    let ios = FakeIOS(now: noon + Double(second)); ios.habits.ignoresSeconds = ignoresSeconds
                    let id = try ios.addLock(), end = try ios.open([id], minutes), opened = ios.now
                    XCTAssertGreaterThanOrEqual(end.timeIntervalSince(opened), Double(minutes * 60)); XCTAssertLessThan(end.timeIntervalSince(opened), Double(minutes * 60 + 60))
                    try ios.run(until: end - 6)
                    XCTAssertTrue(try ios.isOpen(id)); XCTAssertNil(ios.shutAt(id), "\(minutes) min from second \(second)")
                    try ios.run(until: end + 3600)
                    XCTAssertEqual(ios.shutAt(id), end, "\(minutes) min from second \(second), ignoring seconds: \(ignoresSeconds)")
                    XCTAssertFalse(try ios.isOpen(id))
                }
            }
        }
    }

    /// The bug from build 19: the one alarm that mattered didn't count, and nothing else came.
    func testNoSingleAlarmMatters() throws {
        let all: [(String, AlarmEvent)] = ["relock", "backup"].flatMap { n in [AlarmEvent.started, .warned, .ended, .used].map { (n, $0) } }
        for minutes in [1, 5, 30] {
            for (name, event) in all {
                let ios = FakeIOS(now: noon + 37)
                ios.habits.skips = { $0.hasPrefix(name) && $1 == event }
                let id = try ios.addLock(), end = try ios.open([id], minutes)
                try ios.run(until: end + 3600)
                XCTAssertEqual(ios.shutAt(id), end, "without \(name) \(event)")
            }
            for lost in ["relock", "backup"] { // iOS forgets one completely
                let ios = FakeIOS(now: noon + 37)
                ios.habits.skips = { name, _ in name.hasPrefix(lost) }
                let id = try ios.addLock(), end = try ios.open([id], minutes)
                try ios.run(until: end + 3600)
                XCTAssertEqual(ios.shutAt(id), end, "without any \(lost)")
            }
        }
    }

    func testAnyOneAlarmIsEnoughInTheEnd() throws {
        let worst: [(String, AlarmEvent, TimeInterval)] = [("relock", .started, 0), ("relock", .warned, 60), ("relock", .ended, 960),
                                                           ("backup", .warned, 0), ("backup", .ended, 1020), ("backup", .used, 60)]
        for (name, event, limit) in worst {
            let ios = FakeIOS(now: noon + 37)
            ios.habits.skips = { !($0.hasPrefix(name) && $1 == event) }
            let id = try ios.addLock(), end = try ios.open([id], 10)
            try ios.run(until: end + 3600)
            let late = try XCTUnwrap(ios.shutAt(id), "\(name) \(event) alone").timeIntervalSince(end)
            XCTAssertTrue((-5...limit).contains(late), "\(name) \(event) alone was \(late)s late")
        }
    }

    func testKeepsCheckingWhileTheAppIsUsed() throws {
        // Only use counts, and the first few are skipped.
        for skipped in 0..<6 {
            let ios = FakeIOS(now: noon + 37); var seen = 0
            ios.habits.skips = { _, event in
                guard event == .used else { return true }
                seen += 1
                return seen <= skipped
            }
            let id = try ios.addLock(), end = try ios.open([id], 10)
            try ios.run(until: end + 3600)
            let late = try XCTUnwrap(ios.shutAt(id), "after \(skipped) skipped").timeIntervalSince(end)
            XCTAssertLessThanOrEqual(late, Double(Sessions.extraUse[skipped] * 60) + 60)
        }
    }

    func testOpeningHoldfastLocksWhenEverythingElseFails() throws {
        let ios = FakeIOS(now: noon); ios.habits.skips = { _, _ in true }
        let id = try ios.addLock(), end = try ios.open([id], 10)
        try ios.run(until: end + 3600)
        XCTAssertNil(ios.shutAt(id))
        XCTAssertEqual(try ios.sessions.check(now: ios.now).shut, [id: end])
    }

    func testSessionsThatOverlapEndSeparately() throws {
        for lost in ["", "relock"] {
            let ios = FakeIOS(now: noon + 12); ios.habits.ignoresSeconds = true; ios.habits.skips = { name, _ in !lost.isEmpty && name.hasPrefix(lost) }
            let ids = try (0..<4).map { _ in try ios.addLock() }
            var ends: [UUID: Date] = [:]
            for (id, minutes) in zip(ids, [30, 5, 12, 5]) { ends[id] = try ios.open([id], minutes); try ios.run(until: ios.now + 40) }
            try ios.run(until: noon + 7200)
            for id in ids {
                let late = try XCTUnwrap(ios.shutAt(id)).timeIntervalSince(ends[id]!)
                XCTAssertTrue((-5...60).contains(late), "\(late)s late, lost: \(lost)")
            }
        }
    }

    func testAnOldAlarmNeverCutsANewSessionShort() throws {
        let ios = FakeIOS(now: noon + 20); ios.habits.late = { _, _ in 170 }; ios.habits.twice = true
        let id = try ios.addLock()
        try ios.open([id], 5)
        try ios.run(until: noon + 120)
        _ = try ios.sessions.relock(id) // "Lock it now", then open it again
        XCTAssertFalse(try ios.isOpen(id))
        let end = try ios.open([id], 10)
        try ios.run(until: end - 6)
        XCTAssertTrue(try ios.isOpen(id)); XCTAssertNil(ios.shutAt(id))
        try ios.run(until: end + 3600)
        XCTAssertEqual(ios.shutAt(id), end + 170)
    }

    func testLocksOpenedTogetherShutTogether() throws {
        let ios = FakeIOS(now: noon + 5); let ids = [try ios.addLock(), try ios.addLock()], end = try ios.open(ids, 5)
        try ios.run(until: end + 60)
        XCTAssertEqual(ids.map(ios.shutAt), [end, end])
    }

    func testFocusEndsOnTimeAndCutsSessionsShort() throws {
        for lost in ["", "focus", "backup"] {
            let ios = FakeIOS(now: noon + 41); ios.habits.ignoresSeconds = true; ios.habits.skips = { name, _ in name == lost }
            let id = try ios.addLock()
            try ios.open([id], 30)
            let end = try XCTUnwrap(ios.sessions.startFocus(minutes: 25, now: ios.now).focusEnd(now: ios.now))
            XCTAssertFalse(try ios.isOpen(id)); XCTAssertFalse(ios.running.contains(Sessions.relockName(id)))
            try ios.run(until: end - 6); XCTAssertNotNil(try ios.file.read().focusEnd(now: ios.now), "not early")
            try ios.run(until: end + 1); XCTAssertNil(try ios.file.read().focusEnd(now: end - 1), "cleared by an alarm, not only by the clock")
        }
    }

    func testAnUnlockIsRefusedIfIOSRefusesTheAlarm() throws {
        struct Refuses: AlarmCenter { var running: Set<String> { [] }; func start(_: Alarm) throws { throw CocoaError(.featureUnsupported) }; func stop(_: [String]) {} }
        let ios = FakeIOS(now: noon), id = try ios.addLock()
        try ios.file.update { _ = try $0.startWait(id, purpose: .open, now: noon, calendar: FakeIOS.calendar) }
        XCTAssertThrowsError(try Sessions(file: ios.file, center: Refuses(), calendar: FakeIOS.calendar).open([id], minutes: 5, intention: nil, now: noon + 1))
        ios.now = noon + 2
        XCTAssertFalse(try ios.isOpen(id))
        XCTAssertEqual(try ios.file.read().opensToday(id, now: ios.now, calendar: FakeIOS.calendar), 0, "it doesn't cost an open either")
    }

    func testLostAlarmsAreSetAgainAndOldOnesDropped() throws {
        let ios = FakeIOS(now: noon), id = try ios.addLock(), end = try ios.open([id], 30)
        ios.stop(Array(ios.running)) // a restart, for example
        ios.now = noon + 300
        try ios.sessions.sync(ios.file.read(), now: ios.now)
        XCTAssertEqual(ios.running, [Sessions.relockName(id), Sessions.backup])
        try ios.run(until: end + 1); XCTAssertEqual(ios.shutAt(id), end)
        try ios.sessions.sync(ios.file.read(), now: ios.now)
        XCTAssertTrue(ios.running.isEmpty)
    }

    func testStaysWithinIOSLimits() throws {
        let ios = FakeIOS(now: noon), ids = try (0..<AppState.maxUnlocked).map { _ in try ios.addLock() }
        for id in ids { try ios.open([id], 60) }
        let extra = try ios.addLock(); XCTAssertThrowsError(try ios.open([extra], 5))
        _ = try ios.sessions.startFocus(minutes: 60, now: ios.now)
        XCTAssertLessThanOrEqual(ios.most + 1 + AppState.maxWindows, 20, "with daily limits and schedules")
    }

    /// iOS only gets hours and minutes, so midnight, New Year and both clock changes are where they could mean another moment.
    func testTimesSurviveBeingWrittenForIOS() throws {
        for (m, d, h, min) in [(12, 28, 12, 0), (12, 28, 0, 0), (12, 31, 23, 50), (3, 8, 1, 40), (11, 1, 3, 10)] {
            let now = FakeIOS.calendar.date(from: DateComponents(year: 2026, month: m, day: d, hour: h, minute: min, second: 9))!
            for lost in ["none", "relock", "backup"] {
                let ios = FakeIOS(now: now); ios.habits.skips = { name, _ in name.hasPrefix(lost) }
                let id = try ios.addLock(), end = try ios.open([id], 15)
                try ios.run(until: end + 3600)
                XCTAssertEqual(ios.shutAt(id), end, "\(m)/\(d), without \(lost)")
            }
        }
    }

    func testTheBackgroundPartIsWokenRightAway() throws {
        let ios = FakeIOS(now: noon + 37), id = try ios.addLock()
        try ios.open([id], 10); try ios.run(until: ios.now + 1)
        XCTAssertEqual(ios.calls, 1, "the log shows from this whether iOS runs it at all")
        XCTAssertTrue(try ios.isOpen(id))
    }

    func testAnAlarmIOSLostIsSetAgain() throws {
        let ios = FakeIOS(now: noon + 37); ios.habits.skips = { _, _ in true } // everything set at first gets lost
        let id = try ios.addLock(), end = try ios.open([id], 10)
        try ios.run(until: ios.now + 2)
        XCTAssertEqual(ios.calls, 0, "no answer")
        ios.habits.skips = { _, _ in false }
        XCTAssertTrue(try ios.sessions.tryAgain(now: ios.now))
        try ios.run(until: ios.now + 1); XCTAssertEqual(ios.calls, 1, "an answer")
        try ios.run(until: end + 3600); XCTAssertEqual(ios.shutAt(id), end)
        XCTAssertFalse(try ios.sessions.tryAgain(now: ios.now), "nothing left to watch")
    }

    /// iOS can pause Holdfast in the middle of saving. That must not hang the background part, which can still read what's over.
    func testAStuckSaveDoesNotStopTheLock() throws {
        let ios = FakeIOS(now: noon), id = try ios.addLock(), end = try ios.open([id], 5)
        let fd = open(ios.file.url.path + ".lock", O_CREAT | O_RDWR, 0o600); defer { close(fd) }
        XCTAssertEqual(flock(fd, LOCK_EX), 0)
        let start = Date()
        XCTAssertThrowsError(try ios.sessions.check(now: end))
        XCTAssertLessThan(Date().timeIntervalSince(start), 4)
        ios.now = end
        XCTAssertFalse(try ios.isOpen(id))
    }

    /// The background part loads this file and iOS gives it very little memory, so it can't grow with use.
    func testMonthsOfHeavyUseStaySmall() throws {
        let ios = FakeIOS(now: noon), id = try ios.addLock(), history = History(directory: ios.file.url.deletingLastPathComponent())
        var state = try ios.file.read(); let cal = FakeIOS.calendar
        for day in 0..<100 {
            for i in 0..<40 {
                let now = noon + Double(day * 86400 + i * 600)
                _ = try state.startWait(id, purpose: .open, now: now, calendar: cal)
                if i % 2 == 0 { _ = try state.open(id, minutes: 5, intention: "check one message", now: now + 1, calendar: cal) } else { state.cancelWait(id, now: now + 1) }
            }
            if day % 9 == 0 || day == 99 { // someone who rarely opens Holdfast itself
                let all = state, now = noon + Double(day * 86400 + 40 * 600)
                try ios.file.update { $0 = all }
                let log = try history.collect(from: ios.file, now: now)
                state = try ios.file.read(); state.older = log
                var kept = 0
                for d in 0...day { for i in 0..<40 where noon + Double(d * 86400 + i * 600) + 1 > now - 30 * 86400 { kept += 1 } }
                XCTAssertEqual(state.events.count, kept, "nothing lost or counted twice in the last 30 days")
                XCTAssertEqual(state.opensToday(id, now: now, calendar: cal), 20, "today's opens still count")
                XCTAssertEqual(try history.collect(from: ios.file, now: now), log)
            }
        }
        XCTAssertLessThan(try Data(contentsOf: ios.file.url).count, 60_000)
    }

    func testStoppingHalfwayThroughMovingHistoryLosesNothing() throws {
        let ios = FakeIOS(now: noon), id = try ios.addLock(), history = History(directory: ios.file.url.deletingLastPathComponent())
        try ios.open([id], 5)
        let later = noon + 5 * 86400, moving = try ios.file.read().finished(now: later)
        XCTAssertEqual(moving.count, 1)
        try history.update { $0 += moving } // and then the app was closed
        XCTAssertEqual(try history.collect(from: ios.file, now: later), moving)
        XCTAssertTrue(try ios.file.read().events.isEmpty)
    }

    /// Thousands of sessions with random trouble. Never locked early, and always locked by the first alarm that gets through.
    func testRandomTrouble() throws {
        var dice = Dice(seed: 20261228)
        for round in 0..<400 {
            let ios = FakeIOS(now: noon + Double.random(in: 0..<3600, using: &dice))
            let skip = Double.random(in: 0...0.7, using: &dice), late = Double.random(in: 0...90, using: &dice)
            ios.habits.ignoresSeconds = .random(using: &dice); ios.habits.twice = .random(using: &dice); ios.habits.inUse = .random(using: &dice)
            var log = dice
            ios.habits.skips = { _, _ in Double.random(in: 0..<1, using: &log) < skip }
            ios.habits.late = { _, _ in Double.random(in: 0...max(late, 0.1), using: &log) }
            let ids = try (0..<Int.random(in: 1...3, using: &dice)).map { _ in try ios.addLock() }
            for _ in 0..<6 {
                let id = ids.randomElement(using: &dice)!
                if try !ios.isOpen(id) { try ios.open([id], Int.random(in: 1...60, using: &dice)) } else if Bool.random(using: &dice) { _ = try ios.sessions.relock(id) }
                try ios.run(until: ios.now + Double.random(in: 1...1500, using: &dice))
            }
            _ = try ios.sessions.check(now: ios.now + 7200)
            for s in ios.shut { XCTAssertGreaterThanOrEqual(s.at, s.due - 5, "round \(round): locked early by \(s.by)") }
            XCTAssertTrue(try ios.file.read().openSessions(now: ios.now + 7200).isEmpty)
        }
    }
}

private struct Dice: RandomNumberGenerator {
    var seed: UInt64
    mutating func next() -> UInt64 { // SplitMix64, so every run gets the same trouble
        seed &+= 0x9E3779B97F4A7C15
        var z = seed; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
