import XCTest
@testable import LockCore

final class PlanTests: XCTestCase {
    private let free = Plan(isPro: false), pro = Plan(isPro: true)

    func testFreeLocksOneApp() {
        XCTAssertTrue(free.canAddLock(having: 0)); XCTAssertFalse(free.canAddLock(having: 1)); XCTAssertTrue(pro.canAddLock(having: 9))
        XCTAssertTrue(free.canLock(apps: 1, categories: 0, sites: 0, unchanged: false))
        XCTAssertFalse(free.canLock(apps: 2, categories: 0, sites: 0, unchanged: false))
        XCTAssertFalse(free.canLock(apps: 0, categories: 1, sites: 0, unchanged: false))
        XCTAssertFalse(free.canLock(apps: 0, categories: 0, sites: 1, unchanged: false))
        XCTAssertTrue(free.canLock(apps: 12, categories: 2, sites: 0, unchanged: true), "a lock made with Pro can still be edited")
        XCTAssertTrue(pro.canLock(apps: 50, categories: 9, sites: 9, unchanged: false))
    }
    func testWhatEachChallengeNeeds() {
        func need(_ c: Challenge, before: Challenge? = nil) -> ProFeature? { free.missing(for: c, before: before, ownNotes: ["Biology"]) }
        XCTAssertNil(need(.ads(count: 3))); XCTAssertNil(need(.timer(seconds: 30))); XCTAssertNil(need(.math(level: .hard, count: 5))); XCTAssertNil(need(.move(kind: .steps, count: 50)))
        XCTAssertNil(need(.learn(topic: Catalog.anything, count: 1))); XCTAssertNil(need(.learn(topic: "Biology", count: 1)))
        XCTAssertEqual(need(.learn(topic: "History", count: 1)), .topics)
        XCTAssertEqual(need(.learn(topic: Catalog.current, count: 1)), .topics)
        XCTAssertEqual(need(.move(kind: .squats, count: 5)), .moves)
        XCTAssertNil(need(.learn(topic: "History", count: 4), before: .learn(topic: "History", count: 1)), "kept from before")
        XCTAssertNil(need(.move(kind: .squats, count: 9), before: .move(kind: .squats, count: 5)))
        XCTAssertEqual(need(.move(kind: .pushups, count: 9), before: .move(kind: .squats, count: 5)), .moves)
        for c in [Challenge.learn(topic: "History", count: 1), .move(kind: .pushups, count: 1)] { XCTAssertNil(pro.missing(for: c, before: nil, ownNotes: [])) }
    }
    func testRandomLessons() {
        var learn = LearnState()
        for t in Catalog.courses.flatMap(\.topics) { learn.start(t, at: .advanced) }
        var seen = Set<String>()
        for _ in 0..<200 {
            let next = free.next(in: Catalog.anything, learn)
            XCTAssertEqual(next.level, .beginner)
            seen.insert(next.course!.category)
        }
        XCTAssertGreaterThan(seen.count, 5, "from everywhere")
        XCTAssertEqual(pro.next(in: Catalog.anything, learn).level, .advanced)
    }
    func testNotebookNotesQuestionsAndLooks() {
        var learn = LearnState(); let day = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<5 {
            _ = learn.record(LearnEntry(date: day + Double(i), topic: "Coffee", level: .beginner, title: "\(i)", lesson: "l", question: "q", takeaway: "t", answer: "a", keyPoints: []), now: day, calendar: .current)
        }
        learn.hide(learn.entries[4].id)
        XCTAssertEqual(free.notebook(learn).map(\.title), ["3", "2", "1"]); XCTAssertEqual(pro.notebook(learn).count, 4)
        XCTAssertFalse(learn.earned.isEmpty, "badges are still counted without Pro")
        XCTAssertTrue(free.canUpload(today: 1, extra: 0)); XCTAssertFalse(free.canUpload(today: 2, extra: 0)); XCTAssertTrue(free.canUpload(today: 2, extra: 1)); XCTAssertTrue(pro.canUpload(today: 70, extra: 0))
        XCTAssertTrue(free.canAsk(asked: 0)); XCTAssertFalse(free.canAsk(asked: 1)); XCTAssertTrue(pro.canAsk(asked: 99))
        XCTAssertEqual(Look.allCases.filter(free.allows), [.light, .dark]); XCTAssertEqual(Look.allCases.filter(pro.allows).count, 4)
    }
    func testUploadsAreCountedByDayEvenIfDeleted() throws {
        var notes = NotesLibrary(), cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let text = String(repeating: "Mitochondria turn sugar and oxygen into energy for the cell. ", count: 6), day = Date(timeIntervalSince1970: 1_800_000_000)
        let first = try notes.add(name: "One", text: text, now: day)
        try notes.add(name: "Two", text: text, now: day)
        notes.delete(first.id)
        XCTAssertEqual(notes.uploads(on: day, calendar: cal), 2)
        XCTAssertEqual(notes.uploads(on: day + 86400, calendar: cal), 0)
        let old = try JSONDecoder().decode(NotesLibrary.self, from: Data(#"{"all":[]}"#.utf8))
        XCTAssertEqual(old.uploads(on: day, calendar: cal), 0, "notes saved by version 1.0")
    }
    func testNewNotesComeBeforeTheLastLesson() throws {
        var learn = LearnState(), notes = NotesLibrary()
        let day = Date(timeIntervalSince1970: 1_800_000_000), later = day + 90 * 86400
        let text = String(repeating: "Mitochondria turn sugar and oxygen into energy for the cell. ", count: 6)
        func lesson(_ topic: String, _ date: Date) {
            _ = learn.record(LearnEntry(date: date, topic: topic, level: .beginner, title: topic, lesson: "l", question: "q", takeaway: "t", answer: "a", keyPoints: []), now: date, calendar: .current)
        }
        lesson("Coffee", day)
        XCTAssertEqual(learn.current(notes), Catalog.current)
        try notes.add(name: "Biology", text: text, now: later)
        // A review of the last lesson used to come up before the notes.
        XCTAssertEqual(learn.due(now: later).map(\.topic), ["Coffee"])
        XCTAssertTrue(learn.due(now: later, in: "Biology").isEmpty)
        XCTAssertEqual(learn.due(now: later, in: Catalog.current).count, 1); XCTAssertEqual(learn.due(now: later, in: "Coffee").count, 1)
        let course = try XCTUnwrap(Catalog.course(ofTopic: "Coffee"))
        XCTAssertEqual(learn.due(now: later, in: course.name).count, 1); XCTAssertEqual(learn.due(now: later, in: course.category).count, 1)
        XCTAssertTrue(learn.due(now: later, in: try XCTUnwrap(Catalog.courses.first { $0.category != course.category }).category).isEmpty)
        // Continuing means the new notes, until another lesson is done.
        XCTAssertEqual(learn.next(in: learn.current(notes)).topic, "Biology")
        lesson("Coffee", later + 60)
        XCTAssertEqual(learn.current(notes), Catalog.current)
    }
    func testAdChallenge() throws {
        XCTAssertTrue(Challenge.ads(count: 1).isValid); XCTAssertTrue(Challenge.ads(count: 10).isValid)
        XCTAssertFalse(Challenge.ads(count: 0).isValid); XCTAssertFalse(Challenge.ads(count: 11).isValid)
        XCTAssertEqual(try JSONDecoder().decode(Challenge.self, from: JSONEncoder().encode(Challenge.ads(count: 3))), .ads(count: 3))
    }
    func testEarlierPeopleKeepEverything() {
        XCTAssertTrue(Plan.hadItBefore(firstBuild: "18")); XCTAssertFalse(Plan.hadItBefore(firstBuild: "19"))
        XCTAssertFalse(Plan.hadItBefore(firstBuild: "1.0"), "what Apple says in its test environment"); XCTAssertFalse(Plan.hadItBefore(firstBuild: ""))
    }
}
