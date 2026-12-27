import Foundation

/// A repeating time window. `startMinute`/`endMinute` count from midnight; an end
/// earlier than the start means the window runs past midnight.
public struct LockWindow: Codable, Hashable, Sendable {
    public var startMinute: Int
    public var endMinute: Int
    /// Calendar weekdays (1 = Sunday) on which the window *starts*.
    public var weekdays: Set<Int>

    public init(startMinute: Int, endMinute: Int, weekdays: Set<Int>) {
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.weekdays = weekdays
    }

    public var lengthMinutes: Int {
        (endMinute - startMinute + 1440) % 1440
    }

    public func contains(_ date: Date, calendar: Calendar) -> Bool {
        let c = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        let today = c.weekday!, minute = c.hour! * 60 + c.minute!
        let yesterday = today == 1 ? 7 : today - 1
        if startMinute < endMinute {
            return weekdays.contains(today) && minute >= startMinute && minute < endMinute
        }
        return (weekdays.contains(today) && minute >= startMinute)
            || (weekdays.contains(yesterday) && minute < endMinute)
    }
}

public enum Rule: Codable, Hashable, Sendable {
    case always
    case dailyLimit(minutes: Int)
    case schedule(LockWindow)
}

public struct Lock: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// Encoded FamilyActivitySelection. Opaque here so this package builds anywhere.
    public var selection: Data
    public var rule: Rule
    public var waitSeconds: Int
    public var maxSessionMinutes: Int
    /// Opens allowed per day; nil means no cap.
    /// nil only in locks from earlier builds, where a limit was optional.
    private var dailyOpens: Int?
    public static let defaultOpens = 3
    public var opensPerDay: Int { dailyOpens ?? Self.defaultOpens }
    public var enabled: Bool
    /// nil means a timer of `waitSeconds`, which is all the first builds had.
    public var task: Challenge?
    public var challenge: Challenge { task ?? .timer(seconds: waitSeconds) }

    public init(id: UUID = UUID(), name: String, selection: Data, rule: Rule = .always,
                waitSeconds: Int = 60, maxSessionMinutes: Int = 15,
                opensPerDay: Int = Lock.defaultOpens, enabled: Bool = true, task: Challenge? = nil) {
        self.id = id
        self.name = name
        self.selection = selection
        self.rule = rule
        self.waitSeconds = waitSeconds
        self.maxSessionMinutes = maxSessionMinutes
        self.dailyOpens = opensPerDay
        self.enabled = enabled
        self.task = task
    }
}

public enum Purpose: String, Codable, Sendable { case open, edit }

public struct WaitRequest: Codable, Hashable, Sendable {
    public var purpose: Purpose
    public var startedAt: Date
    /// Far in the future until every stage is done, unless it's only a timer.
    public var readyAt: Date
    /// Challenges still to do, in order.
    public var stages: [Challenge]?
    public var stageStartedAt: Date?
}

public struct Route: Codable, Hashable, Sendable {
    public var lockIDs: [UUID]
    /// Opens the app or site that was covered, when we know how.
    public var link: String?
    public var at: Date
    public init(lockIDs: [UUID], link: String?, at: Date) {
        self.lockIDs = lockIDs
        self.link = link
        self.at = at
    }
}

public struct Runtime: Codable, Hashable, Sendable {
    public var limitReachedDay: String?
    public var request: WaitRequest?
    public var unlockedUntil: Date?
    public var editableUntil: Date?
    public init() {}
}

public struct LogEvent: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case opened, resisted }
    public var date: Date
    public var lockID: UUID
    public var kind: Kind
    public var minutes: Int
    public var intention: String?
}

public enum LockStatus: Equatable, Sendable {
    case off
    /// The rule isn't blocking right now (outside its window, or under its limit).
    case idle
    case locked
    case waiting(WaitRequest)
    case ready(WaitRequest)
    case unlocked(until: Date)
}

public enum LockError: Error, Equatable, LocalizedError {
    case notFound, notReady, noOpensLeft, notEditable, tooManyLocks, tooManyWindows
    case tooManyUnlocked, windowTooShort, emptyWindow, badChallenge
    case focusing, nothingToFocus

    public var errorDescription: String? {
        switch self {
        case .notFound: "That lock no longer exists."
        case .notReady: "The wait isn't over yet."
        case .noOpensLeft: "You've used all of today's opens for this lock."
        case .notEditable: "Wait out this lock before changing it."
        case .tooManyLocks: "iOS doesn't allow more locks than this. Add apps to an existing lock instead."
        case .tooManyWindows: "iOS limits how many different schedules can run. Reuse the times of another lock."
        case .tooManyUnlocked: "Too many locks are open at once. Relock one first."
        case .windowTooShort: "A schedule has to be at least 15 minutes long."
        case .emptyWindow: "Choose at least one day."
        case .focusing: "Focus is on. Everything stays locked until it ends."
        case .nothingToFocus: "Lock at least one app first."
        case .badChallenge: "Finish setting up the challenge first."
        }
    }
}
