import Foundation

public enum LearnLevel: Int, Codable, CaseIterable, Comparable, Sendable {
    case beginner, intermediate, advanced, expert
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    /// Correct lessons needed to finish a level.
    public static let passes = 2
    public static let allSteps = passes * allCases.count
    public var points: Int { (rawValue + 1) * 10 }
}

/// One lesson someone answered correctly.
public struct LearnEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var topic: String
    public var level: LearnLevel
    public var title, lesson, question, takeaway, answer: String
    public var keyPoints: [String]
    public var starred = false
    /// Removed from the notebook, e.g. because the AI got it wrong. Still counts as done.
    public var hidden = false
    public var reviewStage = 0
    public var dueAt: Date

    public init(id: UUID = UUID(), date: Date, topic: String, level: LearnLevel, title: String, lesson: String,
                question: String, takeaway: String, answer: String, keyPoints: [String]) {
        self.id = id
        self.date = date
        self.topic = topic
        self.level = level
        self.title = title
        self.lesson = lesson
        self.question = question
        self.takeaway = takeaway
        self.answer = answer
        self.keyPoints = keyPoints
        dueAt = date + LearnState.reviewDays[0] * 86400
    }

    public var course: Course? { Catalog.course(ofTopic: topic) }
    /// Lessons from the first builds didn't keep their question.
    public var canReview: Bool { !hidden && !question.isEmpty && !lesson.isEmpty }
}

public struct LearnRank: Equatable, Sendable {
    public let name: String
    public let points: Int
    public static let all: [LearnRank] = [
        .init(name: "Newcomer", points: 0), .init(name: "Curious", points: 50), .init(name: "Explorer", points: 150),
        .init(name: "Student", points: 350), .init(name: "Scholar", points: 700), .init(name: "Thinker", points: 1200),
        .init(name: "Expert", points: 2000), .init(name: "Sage", points: 3500), .init(name: "Polymath", points: 6000),
    ]
}

public enum Achievement: String, Codable, CaseIterable, Sendable {
    case firstLesson, tenLessons, fiftyLessons, hundredLessons
    case threeDays, sevenDays, thirtyDays, hundredDays
    case threeCategories, sevenCategories, everyCategory
    case levelUp, advanced, mastered
    case courseDone, fiveCourses
    case firstReview, fiftyReviews, longMemory
    case bigDay, ownTopic

    public var title: String { info.0 }
    public var detail: String { info.1 }
    public var icon: String { info.2 }
    public var target: Int { info.3 }

    private var info: (String, String, String, Int) {
        switch self {
        case .firstLesson: ("First step", "Finish a lesson", "figure.walk", 1)
        case .tenLessons: ("Warming up", "Finish 10 lessons", "flame.fill", 10)
        case .fiftyLessons: ("Bookworm", "Finish 50 lessons", "books.vertical.fill", 50)
        case .hundredLessons: ("Hundred club", "Finish 100 lessons", "100.circle.fill", 100)
        case .threeDays: ("Three in a row", "Learn 3 days in a row", "calendar", 3)
        case .sevenDays: ("Full week", "Learn 7 days in a row", "calendar.badge.checkmark", 7)
        case .thirtyDays: ("Monthly habit", "Learn 30 days in a row", "calendar.circle.fill", 30)
        case .hundredDays: ("Unstoppable", "Learn 100 days in a row", "bolt.fill", 100)
        case .threeCategories: ("Wide-eyed", "Learn in 3 categories", "eye.fill", 3)
        case .sevenCategories: ("Well rounded", "Learn in 7 categories", "circle.hexagongrid.fill", 7)
        case .everyCategory: ("Renaissance mind", "Learn in every category", "globe", Catalog.all.count)
        case .levelUp: ("Moving up", "Finish Beginner in a topic", "arrow.up.circle.fill", 1)
        case .advanced: ("Deep diver", "Pass an Advanced lesson", "water.waves", 1)
        case .mastered: ("Topic master", "Finish all four levels of a topic", "crown.fill", 1)
        case .courseDone: ("Course complete", "Finish Beginner in every topic of a course", "graduationcap.fill", 1)
        case .fiveCourses: ("Lifelong learner", "Complete 5 courses", "rosette", 5)
        case .firstReview: ("It stuck", "Pass a review", "checkmark.seal.fill", 1)
        case .fiftyReviews: ("Sharp memory", "Pass 50 reviews", "brain", 50)
        case .longMemory: ("Never forget", "Remember one idea through 5 reviews", "infinity", 5)
        case .bigDay: ("Big day", "Finish 5 lessons in one day", "sun.max.fill", 5)
        case .ownTopic: ("Own path", "Learn about a topic you typed yourself", "pencil", 1)
        }
    }
}

public struct LearnState: Codable, Sendable {
    /// What to teach next.
    public struct Assignment: Equatable, Sendable {
        public var topic: String
        public var level: LearnLevel
        public var course: Course? { Catalog.course(ofTopic: topic) }
        public init(topic: String, level: LearnLevel) {
            self.topic = topic
            self.level = level
        }
    }
    /// What finishing a lesson or review earned.
    public struct Reward: Equatable, Sendable {
        public var points: Int
        public var achievements: [Achievement]
        public var finishedLevel: LearnLevel?
    }

    /// Days until the next review, longer each time it's remembered.
    static let reviewDays: [Double] = [1, 3, 7, 16, 35, 90]
    public static let reviewPoints = 5

    /// Oldest first.
    public private(set) var entries: [LearnEntry] = []
    public private(set) var reviewDates: [Date] = []
    /// Lessons done per topic, so progress doesn't search every entry.
    private var counts: [String: Int] = [:]
    public private(set) var missed = 0
    public private(set) var earned: [Achievement: Date] = [:]
    /// Topics someone chose to start above Beginner.
    public private(set) var startLevels: [String: LearnLevel] = [:]
    public var dailyGoal = 1

    public init() {}

    /// Brings over lessons saved by earlier builds.
    public init(earlier: [Learned], now: Date, calendar: Calendar) {
        entries = earlier.sorted { $0.date < $1.date }.map {
            LearnEntry(date: $0.date, topic: $0.topic, level: .beginner, title: $0.title, lesson: "", question: "",
                       takeaway: $0.takeaway, answer: "", keyPoints: [])
        }
        counts = Dictionary(grouping: entries) { $0.topic }.mapValues(\.count)
        _ = award(now: now, calendar: calendar)
    }

    // MARK: Progress

    /// Steps done in a topic, from 0 to `LearnLevel.allSteps`.
    public func steps(_ topic: String) -> Int {
        min(LearnLevel.allSteps, (startLevels[topic]?.rawValue ?? 0) * LearnLevel.passes + (counts[topic] ?? 0))
    }
    public func level(_ topic: String) -> LearnLevel { LearnLevel(rawValue: steps(topic) / LearnLevel.passes) ?? .expert }
    public func isMastered(_ topic: String) -> Bool { steps(topic) == LearnLevel.allSteps }
    public func hasFinished(_ level: LearnLevel, in topic: String) -> Bool { steps(topic) >= (level.rawValue + 1) * LearnLevel.passes }

    /// Share of a course's four levels that is done.
    public func progress(_ course: Course) -> Double {
        Double(course.topics.reduce(0) { $0 + steps($1) }) / Double(course.topics.count * LearnLevel.allSteps)
    }
    public func isComplete(_ course: Course) -> Bool { course.topics.allSatisfy { hasFinished(.beginner, in: $0) } }

    public mutating func start(_ topic: String, at level: LearnLevel) { startLevels[topic] = level }

    /// Turns a topic, course, category, "current course" or typed topic into the next lesson.
    /// Courses go in order, every topic at one level before the next. Categories pick at random.
    public func next(in scope: String) -> Assignment {
        var topics = [scope]
        if scope == Catalog.current || scope == Catalog.reviews {
            guard let last = entries.last else { return next(in: Catalog.courses[0].name) }
            topics = last.course?.topics ?? [last.topic]
        } else if let course = Catalog.course(named: scope) {
            topics = course.topics
        } else if scope == Catalog.anything {
            return next(in: Catalog.all.randomElement()!.name)
        } else if let category = Catalog.category(named: scope) {
            // Random course first, so a course with more left isn't picked more often.
            let last = entries.last?.topic
            let open = category.courses.map { $0.topics.filter { !isMastered($0) && $0 != last } }.filter { !$0.isEmpty }
            let topic = (open.randomElement() ?? category.courses.map(\.topics).randomElement()!).randomElement()!
            return Assignment(topic: topic, level: level(topic))
        }
        let topic = topics.min { level($0) < level($1) }!
        return Assignment(topic: topic, level: level(topic))
    }

    public func taught(_ topic: String) -> [String] { entries.reversed().filter { $0.topic == topic }.map(\.title) }

    // MARK: Status

    public var points: Int { entries.reduce(0) { $0 + $1.level.points } + reviewDates.count * Self.reviewPoints }
    public var rank: LearnRank { LearnRank.all.last { $0.points <= points }! }
    public var nextRank: LearnRank? { LearnRank.all.first { $0.points > points } }

    public func streak(now: Date, calendar: Calendar) -> Int {
        // Both lists are in date order, so walk back from the end and stop at the first gap.
        var e = entries.count - 1, r = reviewDates.count - 1
        func wasActive(since day: Date) -> Bool {
            var found = false
            while e >= 0, entries[e].date >= day { e -= 1; found = true }
            while r >= 0, reviewDates[r] >= day { r -= 1; found = true }
            return found
        }
        var day = calendar.startOfDay(for: now)
        // Today still counts as open until it's over.
        var count = wasActive(since: day) ? 1 : 0
        while true {
            day = calendar.date(byAdding: .day, value: -1, to: day)!
            guard wasActive(since: day) else { return count }
            count += 1
        }
    }
    private func lessonsToday(now: Date, calendar: Calendar) -> Int {
        let day = calendar.startOfDay(for: now)
        return entries.reversed().prefix { $0.date >= day }.count
    }
    public func doneToday(now: Date, calendar: Calendar) -> Int {
        let day = calendar.startOfDay(for: now)
        return lessonsToday(now: now, calendar: calendar) + reviewDates.reversed().prefix { $0 >= day }.count
    }
    /// Most recent first.
    public var categories: [String] {
        var seen = Set<String>()
        return courses.map(\.category).filter { seen.insert($0).inserted }
    }
    /// Courses with at least one lesson, most recent first.
    public var courses: [Course] {
        var seen = Set<String>()
        return entries.reversed().compactMap { e in e.course.flatMap { seen.insert($0.name).inserted ? $0 : nil } }
    }
    /// Typed topics, most recent first.
    public var ownTopics: [String] {
        var seen = Set<String>()
        return entries.reversed().filter { $0.course == nil && seen.insert($0.topic).inserted }.map(\.topic)
    }

    // MARK: Learning

    public mutating func record(_ entry: LearnEntry, now: Date, calendar: Calendar) -> Reward {
        let before = level(entry.topic), wasMastered = isMastered(entry.topic)
        entries.append(entry)
        counts[entry.topic, default: 0] += 1
        let finished = level(entry.topic) > before || (!wasMastered && isMastered(entry.topic))
        return Reward(points: entry.level.points, achievements: award(now: now, calendar: calendar), finishedLevel: finished ? before : nil)
    }

    public mutating func recordMiss() { missed += 1 }

    /// Lessons ready to be recalled, most overdue first.
    public func due(now: Date) -> [LearnEntry] {
        entries.filter { $0.canReview && $0.dueAt <= now }.sorted { $0.dueAt < $1.dueAt }
    }

    /// The ones a lock may ask about before its own lesson. A lock on one thing, like someone's notes, stays on it.
    public func due(now: Date, in scope: String) -> [LearnEntry] {
        let all = due(now: now)
        if [Catalog.current, Catalog.reviews, Catalog.anything].contains(scope) { return all }
        let topics = Catalog.course(named: scope)?.topics ?? Catalog.category(named: scope)?.courses.flatMap(\.topics) ?? [scope]
        return all.filter { topics.contains($0.topic) }
    }

    /// What "current course" means right now: notes added since the last lesson, or whatever that lesson was from.
    public func current(_ notes: NotesLibrary) -> String {
        guard let new = notes.all.first, new.addedAt > entries.last?.date ?? .distantPast else { return Catalog.current }
        return new.name
    }

    public mutating func review(_ id: UUID, remembered: Bool, now: Date, calendar: Calendar) -> Reward? {
        guard let i = entries.firstIndex(where: { $0.id == id }), entries[i].canReview, entries[i].dueAt <= now else { return nil }
        entries[i].reviewStage = remembered ? entries[i].reviewStage + 1 : 0
        entries[i].dueAt = now + Self.reviewDays[min(entries[i].reviewStage, Self.reviewDays.count - 1)] * 86400
        guard remembered else { missed += 1; return nil }
        reviewDates.append(now)
        return Reward(points: Self.reviewPoints, achievements: award(now: now, calendar: calendar), finishedLevel: nil)
    }

    public mutating func setStarred(_ id: UUID, _ on: Bool) {
        if let i = entries.firstIndex(where: { $0.id == id }) { entries[i].starred = on }
    }
    public mutating func hide(_ id: UUID) {
        if let i = entries.firstIndex(where: { $0.id == id }) { entries[i].hidden = true }
    }

    // MARK: Achievements

    /// How far along an achievement is right now, up to its target.
    public func progress(_ a: Achievement, now: Date, calendar: Calendar) -> Int {
        if earned[a] != nil { return a.target }
        let value: Int
        switch a {
        case .firstLesson, .tenLessons, .fiftyLessons, .hundredLessons: value = entries.count
        case .threeDays, .sevenDays, .thirtyDays, .hundredDays: value = streak(now: now, calendar: calendar)
        case .threeCategories, .sevenCategories, .everyCategory: value = categories.count
        case .levelUp, .mastered:
            let level: LearnLevel = a == .levelUp ? .beginner : .expert
            value = Dictionary(grouping: entries) { $0.topic }.values.filter { es in es.filter { $0.level == level }.count >= LearnLevel.passes }.count
        case .advanced: value = entries.filter { $0.level >= .advanced }.count
        case .courseDone, .fiveCourses: value = courses.filter(isComplete).count
        case .firstReview, .fiftyReviews: value = reviewDates.count
        case .longMemory: value = entries.map(\.reviewStage).max() ?? 0
        case .bigDay: value = lessonsToday(now: now, calendar: calendar)
        case .ownTopic: value = ownTopics.count
        }
        return min(value, a.target)
    }

    /// Achievements stay earned, even after a streak ends.
    private mutating func award(now: Date, calendar: Calendar) -> [Achievement] {
        let new = Achievement.allCases.filter { earned[$0] == nil && progress($0, now: now, calendar: calendar) >= $0.target }
        for a in new { earned[a] = now }
        return new
    }
}
