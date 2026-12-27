import XCTest
@testable import LockCore

final class LearningTests: XCTestCase {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    let t = Date(timeIntervalSince1970: 1_790_000_000)
    let day: TimeInterval = 86400

    func entry(_ topic: String, _ level: LearnLevel = .beginner, _ date: Date? = nil, _ title: String = "T") -> LearnEntry {
        LearnEntry(date: date ?? t, topic: topic, level: level, title: title, lesson: "l", question: "q", takeaway: "k", answer: "a", keyPoints: ["p"])
    }
    @discardableResult func learn(_ s: inout LearnState, _ scope: String, _ date: Date? = nil) -> LearnState.Reward {
        let a = s.next(in: scope)
        return s.record(entry(a.topic, a.level, date), now: date ?? t, calendar: cal)
    }

    func testCatalogIsCompleteAndNamesAreUnique() {
        XCTAssertEqual(Catalog.all.count, 14)
        XCTAssertGreaterThanOrEqual(Catalog.courses.count, 60)
        let topics = Catalog.courses.flatMap(\.topics)
        for c in Catalog.courses { XCTAssertEqual(c.topics.count, 5, c.name) }
        let names = topics + Catalog.courses.map(\.name) + Catalog.all.map(\.name) + [Catalog.current, Catalog.reviews]
        XCTAssertEqual(Dictionary(grouping: names) { $0 }.filter { $1.count > 1 }.keys.sorted(), [])
        for n in names {
            XCTAssertEqual(n, n.trimmingCharacters(in: .whitespaces)); XCTAssertFalse(n.isEmpty)
            XCTAssertTrue(Challenge.learn(topic: n, count: 1).isValid, n)
        }
    }
    func testSearchFindsTopicsCoursesAndCategories() {
        XCTAssertEqual(Catalog.search("black ho").map(\.topic), ["Black holes"])
        XCTAssertEqual(Catalog.search("BAKING").filter { $0.course.name == "Baking" }.count, 5)
        XCTAssertGreaterThan(Catalog.search("history").count, 20)
        XCTAssertTrue(Catalog.search("  ").isEmpty)
    }
    func testTopicsClimbThroughAllFourLevels() {
        var s = LearnState(), seen: [LearnLevel] = [], finished: [LearnLevel] = []
        for _ in 0..<8 {
            seen.append(s.level("Gravity"))
            if let f = learn(&s, "Gravity").finishedLevel { finished.append(f) }
        }
        XCTAssertEqual(seen, [.beginner, .beginner, .intermediate, .intermediate, .advanced, .advanced, .expert, .expert])
        XCTAssertEqual(finished, LearnLevel.allCases)
        XCTAssertTrue(s.isMastered("Gravity"))
        XCTAssertNil(learn(&s, "Gravity").finishedLevel)
        XCTAssertEqual(s.steps("Gravity"), 8)
        XCTAssertEqual(s.points, 2 * (10 + 20 + 30 + 40) + 40)
    }
    func testCoursesCoverEveryTopicBeforeGoingDeeper() {
        var s = LearnState()
        let c = Catalog.course(named: "Oceans")!
        for _ in 0..<10 { XCTAssertFalse(s.isComplete(c)); XCTAssertEqual(s.next(in: "Oceans").level, .beginner); learn(&s, "Oceans") }
        XCTAssertTrue(s.isComplete(c)); XCTAssertEqual(s.progress(c), 0.25)
        XCTAssertNotNil(s.earned[.courseDone])
        XCTAssertEqual(s.next(in: "Oceans"), .init(topic: "Tides", level: .intermediate))
    }
    func testEveryScopeResolves() {
        var s = LearnState()
        XCTAssertEqual(s.next(in: Catalog.current).topic, "Gravity")
        learn(&s, "Coffee")
        XCTAssertEqual(s.next(in: Catalog.current).course?.name, "Food around the world")
        XCTAssertEqual(s.next(in: Catalog.reviews).course?.name, "Food around the world")
        XCTAssertEqual(s.next(in: "Nature").course?.category, "Nature")
        XCTAssertEqual(s.next(in: "Medieval falconry"), .init(topic: "Medieval falconry", level: .beginner))
        learn(&s, "Medieval falconry")
        XCTAssertEqual(s.next(in: Catalog.current).topic, "Medieval falconry")
        XCTAssertEqual(s.ownTopics, ["Medieval falconry"]); XCTAssertNotNil(s.earned[.ownTopic])
    }
    func testCategoriesPickRandomSectionsAndTopics() {
        var s = LearnState()
        let nature = Catalog.category(named: "Nature")!
        let picks = (0..<2000).map { _ in s.next(in: "Nature") }
        XCTAssertEqual(Set(picks.map(\.topic)), Set(nature.courses.flatMap(\.topics)), "every topic comes up")
        for c in nature.courses { XCTAssertGreaterThan(picks.filter { $0.course == c }.count, 200, c.name) }
        for _ in 0..<50 {
            learn(&s, "Nature")
            XCTAssertNotEqual(s.next(in: "Nature").topic, s.entries.last?.topic, "never the same topic twice in a row")
        }
        // Finished topics drop out, until everything is finished.
        for t in nature.courses.flatMap(\.topics) where t != "Tides" { for _ in 0..<8 { learn(&s, t) } }
        XCTAssertEqual(s.next(in: "Nature").topic, "Tides")
        for _ in 0..<8 { learn(&s, "Tides") }
        XCTAssertEqual(s.next(in: "Nature").course?.category, "Nature")
    }
    func testStartingHigherDoesNotHandOutAchievements() {
        var s = LearnState()
        s.start("DNA", at: .expert)
        XCTAssertEqual(s.next(in: "DNA").level, .expert)
        learn(&s, "DNA")
        XCTAssertNil(s.earned[.mastered]); XCTAssertNil(s.earned[.levelUp])
        XCTAssertEqual(learn(&s, "DNA").finishedLevel, .expert)
        XCTAssertNotNil(s.earned[.mastered]); XCTAssertNil(s.earned[.levelUp])
    }
    func testReviewsSpaceOutAndResetWhenForgotten() {
        var s = LearnState(); learn(&s, "Salt")
        let id = s.entries[0].id
        XCTAssertTrue(s.due(now: t + day - 1).isEmpty)
        XCTAssertNil(s.review(id, remembered: true, now: t + 60, calendar: cal), "not due yet, so no farming")
        var now = t + day
        for gap in [3.0, 7, 16, 35, 90, 90] {
            XCTAssertEqual(s.due(now: now).count, 1)
            XCTAssertEqual(s.review(id, remembered: true, now: now, calendar: cal)?.points, 5)
            XCTAssertNil(s.review(id, remembered: true, now: now, calendar: cal))
            XCTAssertTrue(s.due(now: now + gap * day - 1).isEmpty)
            now += gap * day
        }
        XCTAssertNotNil(s.earned[.longMemory])
        XCTAssertNil(s.review(id, remembered: false, now: now, calendar: cal))
        XCTAssertEqual(s.missed, 1); XCTAssertEqual(s.entries[0].dueAt, now + day)
    }
    func testRemovedLessonsLeaveReviewsButKeepProgress() {
        var s = LearnState(); learn(&s, "Salt")
        s.hide(s.entries[0].id)
        XCTAssertTrue(s.due(now: t + 9 * day).isEmpty); XCTAssertEqual(s.points, 10); XCTAssertEqual(s.steps("Salt"), 1)
    }
    func testStreakAcrossDaylightSavingAndGaps() {
        var s = LearnState()
        let start = DateComponents(calendar: cal, year: 2026, month: 10, day: 30, hour: 23, minute: 30).date!
        for i in 0..<7 {
            let d = cal.date(byAdding: .day, value: i, to: start)!
            learn(&s, "Tea", d); XCTAssertEqual(s.streak(now: d, calendar: cal), i + 1)
        }
        XCTAssertNotNil(s.earned[.sevenDays]); XCTAssertNil(s.earned[.thirtyDays])
        let last = cal.date(byAdding: .day, value: 6, to: start)!
        XCTAssertEqual(s.streak(now: cal.date(byAdding: .day, value: 1, to: last)!, calendar: cal), 7, "today isn't over")
        XCTAssertEqual(s.streak(now: cal.date(byAdding: .day, value: 2, to: last)!, calendar: cal), 0)
        XCTAssertNotNil(s.earned[.sevenDays], "stays earned")
    }
    func testAchievementsAreEarnedOnceAndAllReachable() {
        var s = LearnState()
        XCTAssertEqual(learn(&s, "Salt").achievements, [.firstLesson])
        XCTAssertEqual(learn(&s, "Salt").achievements, [.levelUp])
        for a in Achievement.allCases { XCTAssertGreaterThan(a.target, 0); XCTAssertLessThanOrEqual(s.progress(a, now: t, calendar: cal), a.target) }
        for c in Catalog.all { learn(&s, c.name) }
        XCTAssertNotNil(s.earned[.everyCategory]); XCTAssertNotNil(s.earned[.tenLessons]); XCTAssertNotNil(s.earned[.bigDay])
        XCTAssertEqual(Set(Achievement.allCases.map(\.title)).count, Achievement.allCases.count)
    }
    func testRanksRise() {
        var s = LearnState(); XCTAssertEqual(s.rank.name, "Newcomer")
        for _ in 0..<5 { learn(&s, "Animals") }
        XCTAssertEqual(s.points, 50); XCTAssertEqual(s.rank.name, "Curious"); XCTAssertEqual(s.nextRank?.name, "Explorer")
        XCTAssertEqual(LearnRank.all.map(\.points), LearnRank.all.map(\.points).sorted())
    }
    func testEarlierLessonsCarryOverAndSaving() throws {
        // The shape saved by build 8.
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(AppState(startedAt: t))) as! [String: Any]
        json["learnedLog"] = [["date": 100.0, "topic": "Space", "title": "New", "takeaway": "b"], ["date": 50.0, "topic": "Gravity", "title": "Old", "takeaway": "a"]]
        let old = try JSONDecoder().decode(AppState.self, from: JSONSerialization.data(withJSONObject: json)).learned
        XCTAssertEqual(old.count, 2)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let cal = cal, t = t
        let file = JSONFile(directory: dir, name: "learning") { LearnState(earlier: old, now: t, calendar: cal) }
        XCTAssertEqual(try file.read().entries.map(\.title), ["Old", "New"])
        try file.update { s in _ = s.record(LearnEntry(date: t, topic: "Tea", level: .expert, title: "x", lesson: "l", question: "q", takeaway: "", answer: "", keyPoints: []), now: t, calendar: cal); s.start("DNA", at: .advanced) }
        let back = try file.read()
        XCTAssertEqual(back.entries.count, 3); XCTAssertEqual(back.level("DNA"), .advanced); XCTAssertNotNil(back.earned[.firstLesson])
        XCTAssertEqual(back.due(now: t + 99 * day).map(\.title), ["x"], "old lessons have no question to review")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("state.json").path))
    }
    func testStaysFastWithYearsOfLessons() {
        let old = (0..<3000).map { Learned(date: t - Double(3000 - $0) * 8000, topic: Catalog.courses[$0 % Catalog.courses.count].topics[$0 % 5], title: "\($0)", takeaway: "") }
        var s = LearnState(earlier: old, now: t, calendar: cal)
        XCTAssertGreaterThan(s.streak(now: t, calendar: cal), 270)
        let start = Date()
        for _ in 0..<10 { learn(&s, "Animals") }
        for c in Catalog.courses { _ = s.progress(c) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.5, "10 lessons and every progress bar, unoptimised")
    }
}
