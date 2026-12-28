import Foundation

public struct UsageDay: Hashable, Sendable {
    public var day: Date
    public var seconds: TimeInterval
    public init(day: Date, seconds: TimeInterval) { self.day = day; self.seconds = seconds }
}

/// Screen time over the last days, one entry for each, oldest first and ending today.
public struct UsageTotals: Hashable, Sendable {
    public let days: [UsageDay]

    /// Adds up entries for the same day and leaves the missing ones at zero.
    public init(_ found: [UsageDay], last count: Int, now: Date, calendar: Calendar) {
        let byDay = Dictionary(grouping: found) { calendar.startOfDay(for: $0.day) }.mapValues { $0.reduce(0) { $0 + max(0, $1.seconds) } }
        let today = calendar.startOfDay(for: now)
        days = (0..<max(1, count)).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: today).map { UsageDay(day: $0, seconds: byDay[$0] ?? 0) }
        }
    }

    public var today: TimeInterval { days.last?.seconds ?? 0 }
    public var total: TimeInterval { days.reduce(0) { $0 + $1.seconds } }

    /// A usual day. Today isn't over and days without data say nothing, so neither counts.
    public var average: TimeInterval? {
        let full = days.dropLast().filter { $0.seconds > 0 }
        return full.isEmpty ? nil : full.reduce(0) { $0 + $1.seconds } / Double(full.count)
    }
}

/// "4h 12m". Under a minute still says something, because the person did use it.
public func hoursAndMinutes(_ seconds: TimeInterval) -> String {
    let minutes = Int(max(0, seconds) / 60)
    if minutes == 0 { return seconds > 0 ? "<1m" : "0m" }
    let (h, m) = (minutes / 60, minutes % 60)
    return h == 0 ? "\(m)m" : m == 0 ? "\(h)h" : "\(h)h \(m)m"
}
