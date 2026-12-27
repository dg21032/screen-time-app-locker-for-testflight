import Foundation

public struct FocusSession: Codable, Hashable, Sendable {
    public var startedAt: Date
    public var minutes: Int
}

public struct DayCount: Hashable, Sendable {
    public var day: Date
    public var opened, walkedAway: Int
}

extension AppState {
    /// One entry for each of the last days, oldest first, ending today.
    public func lastDays(_ count: Int, now: Date, calendar: Calendar) -> [DayCount] {
        let today = calendar.startOfDay(for: now)
        let byDay = Dictionary(grouping: events) { calendar.startOfDay(for: $0.date) }
        return (0..<count).reversed().compactMap { back in
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            let list = byDay[day] ?? []
            return DayCount(day: day, opened: list.filter { $0.kind == .opened }.count, walkedAway: list.filter { $0.kind == .resisted }.count)
        }
    }

    /// Opens in the last 7 days minus the 7 before. nil until there are two full weeks to compare.
    public func opensChange(now: Date, calendar: Calendar) -> Int? {
        let days = lastDays(14, now: now, calendar: calendar)
        guard let first = days.first?.day, startedAt <= first else { return nil }
        return days.suffix(7).reduce(0) { $0 + $1.opened } - days.prefix(7).reduce(0) { $0 + $1.opened }
    }

    /// First hour of the three hours with the most tries to open something, over four weeks.
    public func temptingHour(now: Date, calendar: Calendar) -> Int? {
        let recent = events.filter { $0.date > now - 28 * 86400 && $0.date <= now }
        guard recent.count >= 5 else { return nil } // fewer than this is chance
        let blocks = Dictionary(grouping: recent) { calendar.component(.hour, from: $0.date) / 3 }
        return blocks.max { ($0.value.count, -$0.key) < ($1.value.count, -$1.key) }.map { $0.key * 3 }
    }

    /// Only time that has really passed counts.
    public func focusMinutes(days: Int, now: Date, calendar: Calendar) -> Int {
        guard let from = calendar.date(byAdding: .day, value: 1 - days, to: calendar.startOfDay(for: now)) else { return 0 }
        return focusSessions.filter { $0.startedAt >= from }.reduce(0) { $0 + min($1.minutes, max(0, Int(now.timeIntervalSince($1.startedAt) / 60))) }
    }
}

/// When to nudge about today's lesson.
public enum Reminder {
    /// The next week of reminders. Opening the app renews them, so they stop by themselves for someone who has left.
    public static func dates(minuteOfDay: Int, goalMet: Bool, now: Date, calendar: Calendar) -> [Date] {
        (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)),
                  let date = calendar.date(bySettingHour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0, of: day),
                  date > now, !(offset == 0 && goalMet) else { return nil }
            return date
        }
    }
}
