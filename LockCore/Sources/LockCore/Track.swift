import Foundation

/// Something that matters for how many days someone has been on track.
public struct TrackMark: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Something is locked from here on, or nothing is any more.
        case started, stopped
        /// What ends a run.
        case overLimit, moreOpens, moreTime, looserRule, fewerApps, turnedOff, deleted, accessOff
        var isSlip: Bool { self != .started && self != .stopped }
    }
    public var date: Date
    public var kind: Kind
    /// The lock's name back then, because it may be gone now.
    public var lock: String?
}

public struct TrackDay: Hashable, Sendable {
    public var day: Date
    /// False for a day on which nothing was locked. It counts neither way.
    public var counts: Bool
    public var slips: [TrackMark]
    public var isOnTrack: Bool { counts && slips.isEmpty }
}

public struct TrackSummary: Equatable, Sendable {
    /// Days in a row up to and including today, the longest run, and all of them together.
    public var current = 0, best = 0, total = 0
}

extension Lock {
    /// How `new` is easier on yourself than this lock, if it is. Another kind of challenge or other hours of the same
    /// length are a change, not a slip.
    public func slip(to new: Lock, fewerApps: Bool) -> TrackMark.Kind? {
        guard enabled else { return nil }
        if !new.enabled { return .turnedOff }
        if new.opensPerDay > opensPerDay { return .moreOpens }
        if new.maxSessionMinutes > maxSessionMinutes { return .moreTime }
        if fewerApps { return .fewerApps }
        switch (rule, new.rule) {
        case (.always, .dailyLimit), (.always, .schedule): return .looserRule
        case (.dailyLimit(let a), .dailyLimit(let b)) where b > a: return .looserRule
        case (.schedule(let a), .schedule(let b)) where b.weeklyMinutes < a.weeklyMinutes: return .looserRule
        default: return nil
        }
    }
}

extension LockWindow {
    var weeklyMinutes: Int { lengthMinutes * weekdays.count }
}

extension AppState {
    /// Every day since the first lock, oldest first, ending today. Empty before that.
    public func trackDays(now: Date, calendar: Calendar) -> [TrackDay] {
        guard let first = trackMarks.first else { return [] }
        let byDay = Dictionary(grouping: trackMarks) { calendar.startOfDay(for: $0.date) }
        let today = calendar.startOfDay(for: now)
        var day = calendar.startOfDay(for: first.date), locked = false, out: [TrackDay] = []
        while day <= today {
            let marks = byDay[day] ?? []
            let slips = marks.filter(\.kind.isSlip)
            out.append(TrackDay(day: day, counts: locked || !marks.isEmpty, slips: slips))
            if let last = marks.last(where: { !$0.kind.isSlip }) { locked = last.kind == .started }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = calendar.startOfDay(for: next)
        }
        return out
    }

    public static func summary(of days: [TrackDay]) -> TrackSummary {
        var s = TrackSummary()
        for day in days {
            s.current = day.isOnTrack ? s.current + 1 : 0
            s.best = max(s.best, s.current)
            if day.isOnTrack { s.total += 1 }
        }
        return s
    }
}
