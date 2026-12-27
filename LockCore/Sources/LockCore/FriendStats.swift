import Foundation

/// The numbers friends can see. They travel as one whole number next to a Game Center score,
/// so they always arrive together and never include a name, an app or a lock.
public struct FriendStats: Equatable, Sendable {
    /// Days since 2020 in the sender's own calendar. Today's numbers mean nothing without it.
    public var day: Int
    public var opened, walkedAway, opensLeft: Int
    public var badges, courses, lessons: Int

    public init(day: Int, opened: Int, walkedAway: Int, opensLeft: Int, badges: Int, courses: Int, lessons: Int) {
        (self.day, self.opened, self.walkedAway, self.opensLeft) = (day, opened, walkedAway, opensLeft)
        (self.badges, self.courses, self.lessons) = (badges, courses, lessons)
    }

    public init(state: AppState, learn: LearnState, now: Date, calendar: Calendar) {
        self.init(day: Self.day(now, calendar: calendar),
                  opened: state.opensToday(now: now, calendar: calendar),
                  walkedAway: state.events.filter { $0.kind == .resisted && calendar.isDate($0.date, inSameDayAs: now) }.count,
                  opensLeft: state.locks.filter(\.enabled).reduce(0) { $0 + state.opensLeft($1, now: now, calendar: calendar) },
                  badges: learn.earned.count, courses: learn.courses.filter(learn.isComplete).count, lessons: learn.entries.count)
    }

    public static func day(_ date: Date, calendar: Calendar) -> Int {
        // Noon, so a clock change can't move it to the wrong day.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        var parts = calendar.dateComponents([.year, .month, .day], from: date)
        parts.hour = 12
        let start = utc.date(from: DateComponents(year: 2020, month: 1, day: 1, hour: 12))!
        return utc.dateComponents([.day], from: start, to: utc.date(from: parts)!).day!
    }

    /// Bits for each number. Together 62, so the result is always a positive Int.
    private static let widths = [15, 8, 8, 9, 6, 7, 9]

    public var packed: Int {
        zip([day, opened, walkedAway, opensLeft, badges, courses, lessons], Self.widths).reduce(0) { total, part in
            total << part.1 | min(max(part.0, 0), 1 << part.1 - 1)
        }
    }

    /// nil when the number can't have come from Holdfast.
    public init?(packed: Int) {
        guard packed > 0, packed >> Self.widths.reduce(0, +) == 0 else { return nil }
        var rest = packed, values: [Int] = []
        for width in Self.widths.reversed() {
            values.insert(rest & (1 << width - 1), at: 0)
            rest >>= width
        }
        guard values[0] > 0 else { return nil }
        self.init(day: values[0], opened: values[1], walkedAway: values[2], opensLeft: values[3], badges: values[4], courses: values[5], lessons: values[6])
    }

    /// Whole days since these were sent. Someone further east can be a day ahead.
    public func age(now: Date, calendar: Calendar) -> Int { max(0, Self.day(now, calendar: calendar) - day) }
}
