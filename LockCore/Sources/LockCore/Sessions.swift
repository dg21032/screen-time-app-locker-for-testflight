import Foundation

/// One schedule given to iOS, which then calls Holdfast back when it starts, `warning` minutes before it ends, when it
/// ends, and once apps were used for some minutes.
///
/// iOS only gets hours and minutes, and repeats it daily. Developers report that it can skip a schedule with a date in it,
/// and that it books a one-time schedule starting "now" for tomorrow. A repeat does no harm: it finds nothing to shut.
public struct Alarm: Equatable, Sendable {
    /// Counts use of what a lock covers, from the moment the alarm is set.
    public struct Use: Equatable, Sendable { public let lock: Lock, minutes: [Int] }
    public let name: String, start: Date, end: Date, warning: Int
    public let uses: [Use]

    /// How the times are written for iOS.
    public static func parts(_ date: Date, _ calendar: Calendar) -> DateComponents { calendar.dateComponents([.hour, .minute], from: date) }
}

public enum AlarmEvent: Equatable, Sendable { case started, warned, ended, used }

/// What sets alarms: iOS in the app, and a stand-in with iOS's bad habits in the tests.
public protocol AlarmCenter {
    var running: Set<String> { get }
    func start(_ alarm: Alarm) throws
    func stop(_ names: [String])
}

/// Opens locks for a while and makes sure they shut again.
///
/// iOS can call back late, early or never, and one missed callback used to leave an app open. So a session has several
/// alarms, and each of them only shuts what is really due (`AppState.expire`):
/// - `relock.<id>`: at the end, again a minute later, and 16 minutes later
/// - `backup`: at the end, then 1, 2, 4, 8 and 15 minutes later while the opened apps are still in use
/// They're all set at the start, because one that iOS skips can't set the next.
public struct Sessions {
    public static let relockPrefix = "relock.", backup = "backup", focus = "focus"
    /// Minutes of extra use after which the apps are checked again. These don't count toward iOS's limit of 20 schedules.
    static let extraUse = [0, 1, 2, 4, 8, 15]

    let file: StateFile, center: any AlarmCenter, calendar: Calendar
    public init(file: StateFile, center: any AlarmCenter, calendar: Calendar) {
        (self.file, self.center, self.calendar) = (file, center, calendar)
    }

    public static func relockName(_ id: UUID) -> String { relockPrefix + id.uuidString }

    /// iOS rejects intervals under 15 minutes, so the interval *starts* when the
    /// session ends. That way sessions can be any length, and its start relocks.
    static func ending(_ name: String, at end: Date) -> Alarm {
        Alarm(name: name, start: end, end: end + 16 * 60, warning: 15, uses: [])
    }

    /// Watches whatever ends first. Its warning comes at the end, and the interval goes on for long enough to count the
    /// extra use, which also keeps it over iOS's minimum of 15 minutes. It starts a minute ago, so it's already running, and
    /// iOS calls back right away. In the testers' log that shows whether the background part works at all.
    static func backup(for state: AppState, now: Date) -> Alarm? {
        let open = state.openSessions(now: now)
        guard let next = nextEnd(state, now: now) else { return nil }
        let uses = state.locks.compactMap { lock in
            open[lock.id].map { end in
                let left = max(1, Int((end.timeIntervalSince(now) / 60).rounded(.up)))
                return Alarm.Use(lock: lock, minutes: extraUse.map { left + $0 })
            }
        }
        return Alarm(name: backup, start: now - 60, end: next + 17 * 60, warning: 17, uses: uses)
    }

    private static func nextEnd(_ state: AppState, now: Date) -> Date? {
        (Array(state.openSessions(now: now).values) + [state.focusEnd(now: now)].compactMap { $0 }).min()
    }

    // MARK: Actions

    public func open(_ ids: [UUID], minutes: Int, intention: String?, now: Date) throws -> AppState {
        let change = { (state: inout AppState) in
            for id in ids { _ = try state.open(id, minutes: minutes, intention: intention, now: now, calendar: calendar) }
        }
        let state = try promised(ids.map { id in (Self.relockName(id), { $0.openSessions(now: now)[id] }) }, change)
        watch(state, now: now)
        return state
    }

    public func startFocus(minutes: Int, now: Date) throws -> AppState {
        let state = try promised([(Self.focus, { $0.focusEnd(now: now) })]) { _ = try $0.startFocus(minutes: minutes, now: now) }
        try? sync(state, now: now) // drops the alarms of sessions it cut short
        watch(state, now: now)
        return state
    }

    /// Tries the change on a copy, sets the alarms that end it, and only then saves it. So if iOS refuses, everything stays shut.
    /// The file is never locked while waiting for iOS: it can take seconds, and the alarms it sends need the file too.
    private func promised(_ alarms: [(name: String, end: (AppState) -> Date?)], _ change: (inout AppState) throws -> Void) throws -> AppState {
        var copy = try file.read()
        try change(&copy)
        for (name, end) in alarms { if let end = end(copy) { try center.start(Self.ending(name, at: end)) } }
        return try file.update { try change(&$0); return $0 }
    }

    public func relock(_ id: UUID) throws -> AppState {
        let state = try file.update { $0.relock(id); return $0 }
        center.stop([Self.relockName(id)])
        return state
    }

    /// Drops alarms nobody needs and sets any that iOS lost.
    public func sync(_ state: AppState, now: Date) throws {
        let running = center.running, open = state.openSessions(now: now)
        let needed = Dictionary(uniqueKeysWithValues: open.map { (Self.relockName($0.key), $0.value) })
        center.stop(running.filter { $0.hasPrefix(Self.relockPrefix) && needed[$0] == nil })
        for (name, end) in needed where !running.contains(name) { try center.start(Self.ending(name, at: end)) }
        if Self.nextEnd(state, now: now) == nil { center.stop([Self.backup]) } else if !running.contains(Self.backup) { watch(state, now: now) }
    }

    private func watch(_ state: AppState, now: Date) {
        if let alarm = Self.backup(for: state, now: now) { try? center.start(alarm) }
    }

    /// Sets the backup again, for when iOS didn't call back right after it was set. False once there's nothing left to watch.
    public func tryAgain(now: Date) throws -> Bool {
        let state = try file.read()
        guard Self.nextEnd(state, now: now) != nil else { return false }
        watch(state, now: now)
        return true
    }

    // MARK: Alarms

    /// Any callback, or Holdfast being opened, comes here. Shuts whatever is due and returns when that should have been.
    public func check(now: Date) throws -> (state: AppState, shut: [UUID: Date]) {
        try file.update { state in let shut = state.expire(now: now); return (state, shut) }
    }

    public func alarm(_ name: String, _ event: AlarmEvent, now: Date) throws -> (state: AppState, shut: [UUID: Date]) {
        let result = try check(now: now)
        // Other sessions may end later. Leaves out one about to end, which its own alarm handles, so this can't go round and round.
        if name == Self.backup, event == .warned, let next = Self.nextEnd(result.state, now: now), next > now + 30 { watch(result.state, now: now) }
        return result
    }
}
