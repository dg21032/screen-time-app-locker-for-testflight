import Foundation

/// Everything the app and its extensions share, plus every rule about when a lock
/// may open. No Screen Time types, so all of it is unit-testable.
public struct AppState: Codable, Sendable {
    // iOS caps monitored activities at 20 per app. We spend 1 on daily limits,
    // up to 8 on schedules, up to 9 on pending relocks, 1 on a backup for those and 1 on focus.
    public static let maxWindows = 8
    public static let maxUnlocked = 9
    public static let maxLocks = 48
    /// The app uses a wait the moment it ends. Anything older is stale, so opens can't be banked.
    public static let claimWindow: TimeInterval = 60
    public static let editWindow: TimeInterval = 10 * 60
    static let maxMarks = 500
    public static let routeWindow: TimeInterval = 10 * 60

    public private(set) var locks: [Lock] = []
    public private(set) var runtime: [UUID: Runtime] = [:]
    /// Today's and yesterday's, which the rules need. Everything older is in `History`, because this file is loaded by the
    /// background part, and iOS stops that when it uses more than a few megabytes: a year of heavy use would take 14.
    private var recent: [LogEvent] = []
    /// The app fills this in from `History`. It's never saved here.
    public var older: [LogEvent] = []
    public var events: [LogEvent] { older + recent }
    private enum CodingKeys: String, CodingKey { case locks, runtime, recent = "events", learnedLog, focusUntil, focusLog, startedAt, route, trackLog }
    /// Newest first. Optional so state saved by earlier builds still loads.
    private var learnedLog: [Learned]?
    /// Every lock is shut until then, whatever its rule. Optional, like the log, for earlier builds.
    private var focusUntil: Date?
    private var focusLog: [FocusSession]?
    /// Oldest first. Optional, like the log, for earlier builds.
    private var trackLog: [TrackMark]?
    public var trackMarks: [TrackMark] { trackLog ?? [] }
    public var startedAt: Date
    /// Set by the shield when someone asks to open what it's covering.
    public var route: Route?

    public init(startedAt: Date = Date()) { self.startedAt = startedAt }

    public static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(c.year!)-\(c.month!)-\(c.day!)"
    }

    public func lock(_ id: UUID) throws -> Lock {
        guard let lock = locks.first(where: { $0.id == id }) else { throw LockError.notFound }
        return lock
    }

    // MARK: Queries

    private func ruleIsBlocking(_ lock: Lock, now: Date, calendar: Calendar) -> Bool {
        guard lock.enabled else { return false }
        if focusEnd(now: now) != nil { return true }
        switch lock.rule {
        case .always: return true
        case .dailyLimit: return runtime[lock.id]?.limitReachedDay == Self.dayKey(now, calendar: calendar)
        case .schedule(let window): return window.contains(now, calendar: calendar)
        }
    }

    public func isUnlocked(_ id: UUID, now: Date) -> Bool {
        (runtime[id]?.unlockedUntil).map { $0 > now } ?? false
    }

    public func shouldShield(_ lock: Lock, now: Date, calendar: Calendar) -> Bool {
        ruleIsBlocking(lock, now: now, calendar: calendar) && !isUnlocked(lock.id, now: now)
    }

    public func request(_ id: UUID, now: Date) -> WaitRequest? {
        guard let r = runtime[id]?.request, now < r.readyAt + Self.claimWindow else { return nil }
        return r
    }

    public func status(_ lock: Lock, now: Date, calendar: Calendar) -> LockStatus {
        if let r = request(lock.id, now: now) { return now >= r.readyAt ? .ready(r) : .waiting(r) }
        guard lock.enabled else { return .off }
        if isUnlocked(lock.id, now: now) { return .unlocked(until: runtime[lock.id]!.unlockedUntil!) }
        return ruleIsBlocking(lock, now: now, calendar: calendar) ? .locked : .idle
    }

    public func canEdit(_ id: UUID, now: Date) -> Bool {
        (runtime[id]?.editableUntil).map { $0 > now } ?? false
    }

    public func opensToday(_ id: UUID? = nil, now: Date, calendar: Calendar) -> Int {
        recent.filter {
            $0.kind == .opened && (id == nil || $0.lockID == id) && calendar.isDate($0.date, inSameDayAs: now)
        }.count
    }

    public func opensLeft(_ lock: Lock, now: Date, calendar: Calendar) -> Int {
        max(0, lock.opensPerDay - opensToday(lock.id, now: now, calendar: calendar))
    }

    /// When the focus session running now ends.
    public func focusEnd(now: Date) -> Date? { focusUntil.flatMap { $0 > now ? $0 : nil } }
    public var focusSessions: [FocusSession] { focusLog ?? [] }

    // MARK: Changes

    public static let focusRange = 5...240

    /// Shuts everything at once. Nothing opens or changes until it ends, so it can't be stopped early.
    public mutating func startFocus(minutes: Int, now: Date) throws -> Date {
        guard focusEnd(now: now) == nil else { throw LockError.focusing }
        guard locks.contains(where: \.enabled) else { throw LockError.nothingToFocus }
        let length = min(max(minutes, Self.focusRange.lowerBound), Self.focusRange.upperBound)
        let until = Self.onTheMinute(now + TimeInterval(length * 60))
        focusUntil = until
        for id in locks.map(\.id) {
            runtime[id]?.request = nil
            runtime[id]?.unlockedUntil = nil
            runtime[id]?.editableUntil = nil
        }
        focusLog = focusSessions.filter { $0.startedAt > now - 400 * 86400 } + [FocusSession(startedAt: now, minutes: length)]
        return until
    }

    /// For iOS's callback at the end, which can come a moment early.
    public mutating func finishFocus(now: Date) {
        if let end = focusUntil, end <= now + 5 { focusUntil = nil }
    }

    /// Drops waits nobody is watching, e.g. after the app was closed partway through one.
    public mutating func cancelAllWaits(now: Date) {
        for lock in locks where runtime[lock.id]?.request != nil { cancelWait(lock.id, now: now) }
    }

    /// Hands over the shield's request once, if it's recent.
    public mutating func takeRoute(now: Date) -> Route? {
        defer { route = nil }
        guard let route, now.timeIntervalSince(route.at) < Self.routeWindow else { return nil }
        let ids = route.lockIDs.filter { id in locks.contains { $0.id == id } }
        return ids.isEmpty ? nil : Route(lockIDs: ids, link: route.link, at: route.at)
    }

    public mutating func add(_ lock: Lock, now: Date) throws {
        guard locks.count < Self.maxLocks else { throw LockError.tooManyLocks }
        try validate(locks + [lock], changed: lock)
        locks.append(lock)
        runtime[lock.id] = Runtime()
        track(now: now)
    }

    /// `fewerApps` is for the caller to say, because only iOS can read what a lock covers.
    public mutating func update(_ lock: Lock, fewerApps: Bool = false, now: Date) throws {
        guard focusEnd(now: now) == nil else { throw LockError.focusing }
        guard let i = locks.firstIndex(where: { $0.id == lock.id }) else { throw LockError.notFound }
        guard canEdit(lock.id, now: now) else { throw LockError.notEditable }
        var next = locks
        next[i] = lock
        try validate(next, changed: lock)
        // Usage is re-measured against the new limit, including time already spent today.
        if locks[i].rule != lock.rule || locks[i].selection != lock.selection {
            runtime[lock.id]?.limitReachedDay = nil
        }
        runtime[lock.id]?.editableUntil = nil // one wait, one change
        if let slip = locks[i].slip(to: lock, fewerApps: fewerApps) { mark(slip, lock.name, now: now) }
        locks = next
        track(now: now)
    }

    public mutating func delete(_ id: UUID, now: Date) throws {
        guard focusEnd(now: now) == nil else { throw LockError.focusing }
        let old = try lock(id)
        guard canEdit(id, now: now) else { throw LockError.notEditable }
        if old.enabled { mark(.deleted, old.name, now: now) }
        locks.removeAll { $0.id == id }
        runtime[id] = nil
        track(now: now)
    }

    /// Notes when days start or stop counting. Also called when the app opens, because Screen Time access can be taken away
    /// in Settings, and because locks from before this existed have no mark yet.
    public mutating func track(accessOff: Bool = false, now: Date) {
        let counting = trackMarks.last { !$0.kind.isSlip }?.kind == .started
        let locked = !accessOff && locks.contains(where: \.enabled)
        guard counting != locked else { return }
        if accessOff { mark(.accessOff, nil, now: now) }
        mark(locked ? .started : .stopped, nil, now: now)
    }

    private mutating func mark(_ kind: TrackMark.Kind, _ name: String?, now: Date) {
        var all = trackMarks + [TrackMark(date: now, kind: kind, lock: name)]
        // The background part loads this too, so it can't grow for ever. What's left still has to begin with a start.
        if all.count > Self.maxMarks {
            all.removeFirst(all.count - Self.maxMarks)
            if all[0].kind != .started { all[0] = TrackMark(date: all[0].date, kind: .started, lock: nil) }
        }
        trackLog = all
    }

    private func validate(_ all: [Lock], changed: Lock) throws {
        guard changed.challenge.isValid else { throw LockError.badChallenge }
        if case .schedule(let w) = changed.rule {
            guard w.lengthMinutes >= 15 else { throw LockError.windowTooShort }
            guard !w.weekdays.isEmpty else { throw LockError.emptyWindow }
        }
        guard Self.windows(in: all).count <= Self.maxWindows else { throw LockError.tooManyWindows }
    }

    /// Distinct start/end pairs in use. Locks with the same hours share one monitor.
    public static func windows(in locks: [Lock]) -> Set<[Int]> {
        Set(locks.compactMap {
            guard $0.enabled, case .schedule(let w) = $0.rule else { return nil }
            return [w.startMinute, w.endMinute]
        })
    }

    @discardableResult
    public mutating func startWait(_ id: UUID, purpose: Purpose, now: Date, calendar: Calendar) throws -> WaitRequest {
        try startWaits([id], purpose: purpose, now: now, calendar: calendar)
    }

    /// Starts one shared request for every lock covering an app. If the same request is
    /// already running it's returned unchanged, so tapping again never restarts or shortens it.
    @discardableResult
    public mutating func startWaits(_ ids: [UUID], purpose: Purpose, now: Date, calendar: Calendar) throws -> WaitRequest {
        guard focusEnd(now: now) == nil else { throw LockError.focusing }
        let covering = try ids.map(lock)
        guard !covering.isEmpty else { throw LockError.notFound }
        let running = ids.map { request($0, now: now) }
        if let first = running[0], first.purpose == purpose, running.allSatisfy({ $0 == first }) { return first }
        if purpose == .open, covering.contains(where: { opensLeft($0, now: now, calendar: calendar) == 0 }) {
            throw LockError.noOpensLeft
        }
        let stages = purpose == .edit ? [.timer(seconds: covering.map(\.challenge.editWait).max() ?? Challenge.defaultEditWait)] : Challenge.merged(covering.map(\.challenge))
        var ready = Date.distantFuture
        if stages.count == 1, case .timer(let seconds) = stages[0] { ready = now + TimeInterval(seconds) }
        let r = WaitRequest(purpose: purpose, startedAt: now, readyAt: ready, stages: stages, stageStartedAt: now)
        for id in ids { runtime[id, default: Runtime()].request = r }
        return r
    }

    /// Marks the current challenge done. Returns true when none are left.
    public mutating func completeStage(_ ids: [UUID], now: Date) throws -> Bool {
        guard let first = ids.first, var r = runtime[first]?.request, // however long they took to tap Continue
             
              ids.allSatisfy({ runtime[$0]?.request == r }), let stage = r.stages?.first else { throw LockError.notReady }
        if case .timer(let seconds) = stage, now < (r.stageStartedAt ?? r.startedAt) + TimeInterval(seconds) {
            throw LockError.notReady
        }
        r.stages?.removeFirst()
        r.stageStartedAt = now
        let done = r.stages?.isEmpty ?? true
        if done { r.readyAt = now }
        for id in ids { runtime[id]?.request = r }
        return done
    }

    /// Lessons saved by the first build that had them. New ones go in `LearnState`.
    public var learned: [Learned] { learnedLog ?? [] }

    /// Walking away from an open counts as a win; backing out of an edit doesn't.
    public mutating func cancelWait(_ id: UUID, now: Date) {
        if request(id, now: now)?.purpose == .open { log(id, .resisted, minutes: 0, intention: nil, now: now) }
        runtime[id]?.request = nil
    }

    /// iOS seems to look at its alarms once a minute and to ignore the seconds, so one set for 3:42:37 may come at 3:42:00, when
    /// the session isn't over. Everything therefore ends on a whole minute, up to 59 seconds later than asked.
    static func onTheMinute(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.up) * 60)
    }

    /// Uses a finished wait to open the lock. Returns when it relocks.
    public mutating func open(_ id: UUID, minutes: Int, intention: String?, now: Date, calendar: Calendar) throws -> Date {
        guard focusEnd(now: now) == nil else { throw LockError.focusing }
        let lock = try lock(id)
        guard let r = request(id, now: now), r.purpose == .open, now >= r.readyAt else { throw LockError.notReady }
        if opensLeft(lock, now: now, calendar: calendar) == 0 { throw LockError.noOpensLeft }
        guard locks.filter({ isUnlocked($0.id, now: now) && $0.id != id }).count < Self.maxUnlocked else {
            throw LockError.tooManyUnlocked
        }
        let length = min(max(1, minutes), lock.maxSessionMinutes)
        // With a daily limit there's nothing to open until the limit is used up.
        if case .dailyLimit = lock.rule, shouldShield(lock, now: now, calendar: calendar) { mark(.overLimit, lock.name, now: now) }
        let until = Self.onTheMinute(now + TimeInterval(length * 60))
        runtime[id]?.request = nil
        runtime[id]?.unlockedUntil = until
        log(id, .opened, minutes: length, intention: intention, now: now)
        return until
    }

    public mutating func beginEdit(_ id: UUID, now: Date) throws {
        guard let r = request(id, now: now), r.purpose == .edit, now >= r.readyAt else { throw LockError.notReady }
        runtime[id]?.request = nil
        runtime[id]?.editableUntil = now + Self.editWindow
    }

    /// Ends every session whose time is up, and says which. Any alarm may call this at any moment: one that comes early
    /// or belongs to an older session changes nothing. A few seconds early still counts, because iOS isn't exact.
    public mutating func expire(now: Date) -> [UUID: Date] {
        finishFocus(now: now)
        let done = runtime.compactMapValues(\.unlockedUntil).filter { $0.value <= now + 5 }
        for id in done.keys { relock(id) }
        return done
    }

    /// When each open lock has to shut again.
    public func openSessions(now: Date) -> [UUID: Date] {
        Dictionary(uniqueKeysWithValues: locks.compactMap { l in runtime[l.id]?.unlockedUntil.flatMap { $0 > now ? (l.id, $0) : nil } })
    }

    public mutating func relock(_ id: UUID) { runtime[id]?.unlockedUntil = nil }

    public mutating func limitReached(_ id: UUID, now: Date, calendar: Calendar) {
        guard let lock = try? lock(id), case .dailyLimit = lock.rule else { return }
        runtime[id, default: Runtime()].limitReachedDay = Self.dayKey(now, calendar: calendar)
    }

    private mutating func log(_ id: UUID, _ kind: LogEvent.Kind, minutes: Int, intention: String?, now: Date) {
        recent.append(LogEvent(date: now, lockID: id, kind: kind, minutes: minutes, intention: intention))
    }

    /// What can move to `History`. Two whole days stay, so no change of time zone can bring back opens already used.
    public func finished(now: Date) -> [LogEvent] { recent.filter { $0.date < now - 48 * 3600 } }
    public mutating func forget(_ moved: [LogEvent]) {
        let moved = Set(moved)
        recent.removeAll { moved.contains($0) }
    }
}
