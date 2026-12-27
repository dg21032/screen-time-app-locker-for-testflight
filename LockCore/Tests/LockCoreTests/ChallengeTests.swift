import XCTest
@testable import LockCore

final class ChallengeTests: XCTestCase {
    let cal = Calendar(identifier: .gregorian)
    let t = Date(timeIntervalSince1970: 1_790_000_000)

    // MARK: Unlocking

    func state(_ tasks: [Challenge]) throws -> (AppState, [UUID]) {
        var s = AppState(startedAt: t)
        let locks = tasks.map { Lock(name: "A", selection: Data(), task: $0) }
        for l in locks { try s.add(l, now: t) }
        return (s, locks.map(\.id))
    }
    func testChallengeLocksNeverOpenByWaiting() throws {
        var (s, ids) = try state([.math(level: .easy, count: 3)])
        try s.startWaits(ids, purpose: .open, now: t, calendar: cal)
        XCTAssertThrowsError(try s.open(ids[0], minutes: 5, intention: nil, now: t + 86400 * 30, calendar: cal))
        XCTAssertTrue(try s.completeStage(ids, now: t + 60))
        XCTAssertNoThrow(try s.open(ids[0], minutes: 5, intention: nil, now: t + 60, calendar: cal))
        XCTAssertThrowsError(try s.open(ids[0], minutes: 5, intention: nil, now: t + 61, calendar: cal))
    }
    func testEveryStageIsRequiredAndTimersCannotBeSkipped() throws {
        var (s, ids) = try state([.timer(seconds: 60), .move(kind: .squats, count: 5), .timer(seconds: 120), .move(kind: .squats, count: 5)])
        let r = try s.startWaits(ids, purpose: .open, now: t, calendar: cal)
        XCTAssertEqual(r.stages, [.timer(seconds: 120), .move(kind: .squats, count: 5)])
        XCTAssertThrowsError(try s.completeStage(ids, now: t + 119))
        XCTAssertFalse(try s.completeStage(ids, now: t + 120))
        XCTAssertThrowsError(try s.open(ids[0], minutes: 5, intention: nil, now: t + 121, calendar: cal))
        XCTAssertTrue(try s.completeStage(ids, now: t + 150))
        for id in ids { XCTAssertNoThrow(try s.open(id, minutes: 5, intention: nil, now: t + 150, calendar: cal)) }
    }
    func testFinishedTimerWaitsForContinue() throws {
        var (s, ids) = try state([.timer(seconds: 30)])
        try s.startWaits(ids, purpose: .open, now: t, calendar: cal)
        XCTAssertThrowsError(try s.completeStage(ids, now: t + 29))
        XCTAssertTrue(try s.completeStage(ids, now: t + 3600))
        XCTAssertNoThrow(try s.open(ids[0], minutes: 5, intention: nil, now: t + 3600, calendar: cal))
        try s.startWaits(ids, purpose: .open, now: t + 7200, calendar: cal)
        s.cancelAllWaits(now: t + 7300)
        XCTAssertThrowsError(try s.completeStage(ids, now: t + 7301), "leaving after it ends still cancels")
    }
    func testQuotesAreSourcedAndAILinesSaySo() {
        XCTAssertGreaterThan(Quotes.real.count, 20)
        XCTAssertEqual(Set(Quotes.real.map(\.text)).count, Quotes.real.count)
        for q in Quotes.real { XCTAssertFalse(q.source?.isEmpty ?? true, q.text); XCTAssertFalse(q.credit.contains("AI")) }
        let line = Quotes.aiLine(" \"March before the doubt wakes up.\"\n", spiritOf: "Napoleon Bonaparte")
        XCTAssertEqual(line?.text, "March before the doubt wakes up.")
        XCTAssertEqual(line?.credit, "Written by AI in the spirit of Napoleon Bonaparte")
        XCTAssertNil(Quotes.aiLine("Sure!", spiritOf: "Seneca"))
        XCTAssertNil(Quotes.aiLine("As Seneca once said, time is short", spiritOf: "Seneca"))
        XCTAssertNil(Quotes.aiLine(String(repeating: "word ", count: 40), spiritOf: "Seneca"))
    }
    func testLeavingLosesFinishedStages() throws {
        var (s, ids) = try state([.math(level: .easy, count: 1)])
        try s.startWaits(ids, purpose: .open, now: t, calendar: cal)
        _ = try s.completeStage(ids, now: t + 5)
        s.cancelAllWaits(now: t + 6)
        XCTAssertThrowsError(try s.open(ids[0], minutes: 5, intention: nil, now: t + 7, calendar: cal))
        XCTAssertThrowsError(try s.completeStage(ids, now: t + 7))
    }
    func testAnotherLocksRequestCannotBeBorrowed() throws {
        var (s, ids) = try state([.timer(seconds: 1), .math(level: .hard, count: 9)])
        try s.startWaits([ids[0]], purpose: .open, now: t, calendar: cal)
        XCTAssertThrowsError(try s.completeStage(ids, now: t + 5))
        XCTAssertThrowsError(try s.open(ids[1], minutes: 1, intention: nil, now: t + 5, calendar: cal))
    }
    func testBadChallengesAreRefused() {
        for c: Challenge in [.timer(seconds: 0), .math(level: .easy, count: 0), .learn(topic: "  ", count: 3), .learn(topic: "Space", count: 0), .move(kind: .steps, count: 1), .move(kind: .pushups, count: 0)] {
            XCTAssertThrowsError(try state([c]))
        }
    }
    func testLocksFromEarlierBuildsBecomeTimers() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"A","selection":"","rule":{"always":{}},"waitSeconds":45,"maxSessionMinutes":5,"enabled":true}"#
        XCTAssertEqual(try JSONDecoder().decode(Lock.self, from: Data(old.utf8)).challenge, .timer(seconds: 45))
    }
    // MARK: Math

    /// Works the answer out from the text alone, the way a person would.
    func solve(_ text: String) -> Int? {
        let n = text.split { !$0.isNumber }.compactMap { Int($0) }
        if text.hasPrefix("A train") { return n[0] * n[1] / 60 }
        if text.hasPrefix("A price") { return n[0] * (100 - n[1]) / 100 }
        if text.contains("% of") { return n[0] * n[1] / 100 }
        if text.contains("x −") {
            let right = text.contains("x + -") ? -n[3] : n[3]
            return (right + n[1]) / (n[0] - n[2])
        }
        if text.contains("x +") { return (n[2] - n[1]) / n[0] }
        if text.hasPrefix("(") { return (n[0] + n[1]) * n[2] }
        if n.count == 4 { return n[0] * n[1] - n[2] * n[3] }
        if n.count == 3 { return n[0] * n[1] + n[2] }
        return text.contains("×") ? n[0] * n[1] : text.contains("÷") ? n[0] / n[1] : text.contains("+") ? n[0] + n[1] : n[0] - n[1]
    }
    func testEveryGeneratedProblemHasTheRightWholeAnswer() {
        for level in MathLevel.allCases {
            for _ in 0..<20_000 {
                let p = MathDrill.make(level)
                XCTAssertEqual(solve(p.text), p.answer, p.text)
                XCTAssertGreaterThanOrEqual(p.answer, 0, p.text)
                XCTAssertFalse(p.text.contains("-"), p.text)
            }
        }
    }
    func testWrongAnswersCostAPointAndForceAPause() {
        var d = MathDrill(level: .easy, needed: 3)
        XCTAssertEqual(d.submit(d.problem.answer, now: t), .right)
        let missed = d.problem
        XCTAssertEqual(d.submit(missed.answer + 1, now: t), .wrong(answer: missed.answer))
        XCTAssertEqual(d.solved, 0)
        XCTAssertNotEqual(d.problem, missed)
        XCTAssertEqual(d.submit(d.problem.answer, now: t + 7), .tooSoon)
        for i in 0..<3 { XCTAssertFalse(d.isDone); XCTAssertEqual(d.submit(d.problem.answer, now: t + 8 + Double(i)), .right) }
        XCTAssertTrue(d.isDone)
    }
    func testGuessingDoesNotWork() {
        var now = t, d = MathDrill(level: .easy, needed: 3)
        for _ in 0..<5000 { _ = d.submit(Int.random(in: 0...1000), now: now); now += 8; XCTAssertFalse(d.isDone) }
    }

    // MARK: Learning

    let lesson = "Plants make food through photosynthesis. Chlorophyll in their leaves absorbs sunlight, mostly red and blue light, and reflects green. That energy turns water and carbon dioxide into sugar and releases oxygen."
    let question = "Why do most leaves look green to us?"
    func check(_ a: String, _ earlier: [String] = []) -> AnswerCheck.Problem? {
        AnswerCheck.problem(with: a, lesson: lesson, question: question, earlier: earlier)
    }
    func testBadAnswersNeverReachTheJudge() {
        XCTAssertEqual(check(""), .tooShort)
        XCTAssertEqual(check("I don't know"), .tooShort)
        XCTAssertEqual(check("... !!! ??? ,,, ... !!! ??? ,,, ..."), .tooShort)
        XCTAssertEqual(check("green green green green green green green green green"), .repetitive)
        XCTAssertEqual(check("a b c d e f g h i j k"), .repetitive)
        XCTAssertEqual(check("Chlorophyll in their leaves absorbs sunlight, mostly red and blue light"), .copied)
        XCTAssertEqual(check("CHLOROPHYLL in their leaves   absorbs sunlight mostly — so there you go"), .copied)
        XCTAssertEqual(check("why do most leaves look green to us because they do"), .copied)
        let good = "The pigment soaks up red and blue but bounces green back to our eyes"
        XCTAssertNil(check(good))
        XCTAssertEqual(check(good + " always", [good]), .repeated)
        XCTAssertNil(check("Sugar gets built using energy from the sun plus water and air", [good]))
    }
    func testWordsLeftMatchesTheTooShortRule() {
        for (text, left) in [("", 5), ("blue light", 3), ("  blue,  light... ", 3), ("blue light gets thrown around", 0), ("one two three four five six", 0)] {
            XCTAssertEqual(AnswerCheck.wordsLeft(text), left, text)
            XCTAssertEqual(check(text) == .tooShort, left > 0, text)
        }
    }
    func testANewQuestionIsReallyNew() {
        let asked = ["Why does the sky look blue during the day?"]
        XCTAssertFalse(AnswerCheck.isNewQuestion("Why does the sky look blue in the day?", asked: asked))
        XCTAssertFalse(AnswerCheck.isNewQuestion("Why blue?", asked: []))
        XCTAssertTrue(AnswerCheck.isNewQuestion("Why does the sky turn red at sunset?", asked: asked))
    }
    func testAnswerIsAcceptedAfterAShortOne() {
        XCTAssertEqual(check("blue light"), .tooShort)
        XCTAssertNil(check("blue light gets thrown around by the air"))
    }
    func testShortAndPartlyBorrowedAnswersAreFine() {
        XCTAssertNil(check("Because leaves bounce green light back"))
        XCTAssertNil(check("Chlorophyll in their leaves absorbs sunlight, mostly the other colours, and whatever is left over bounces back toward us as green"))
    }
    func testGradersMustAgreeToPassButDoubtMeansAnotherTry() {
        func f(_ g: AnswerCheck.Outcome, _ q: Bool = true, _ a: Bool = false, _ i: Bool = false) -> AnswerCheck.Outcome {
            AnswerCheck.outcome(grade: g, quoteIsReal: q, auditorObjects: a, givesInstructions: i)
        }
        XCTAssertEqual(f(.right), .right)
        XCTAssertEqual(f(.right, false), .partly); XCTAssertEqual(f(.right, true, true), .partly)
        XCTAssertEqual(f(.partly), .partly); XCTAssertEqual(f(.wrong), .wrong)
        XCTAssertEqual(f(.right, true, false, true), .wrong)
    }
    func testJudgeCannotInventEvidence() {
        let a = "The pigment soaks up red and blue but bounces green back to our eyes"
        XCTAssertTrue(AnswerCheck.quoteIsReal("bounces green back to our eyes", in: a))
        XCTAssertTrue(AnswerCheck.quoteIsReal("“soaks up red and blue”", in: a))
        XCTAssertFalse(AnswerCheck.quoteIsReal("chlorophyll reflects green light", in: a))
        XCTAssertFalse(AnswerCheck.quoteIsReal("green", in: a))
        XCTAssertFalse(AnswerCheck.quoteIsReal("", in: a))
    }

    // MARK: Movement

    func squat(_ hip: Double) -> Pose { Pose(shoulder: .init(100, hip + 100), hip: .init(100, hip), ankle: .init(100, 0)) }
    /// Side view of a push-up; bend 0 is straight arms, 1 is the bottom.
    func pushup(_ bend: Double) -> Pose {
        let y = 100 - 60 * bend
        return Pose(shoulder: .init(0, y), hip: .init(120, y * 0.7), ankle: .init(260, 10),
                    elbow: .init(-50 * bend, y / 2), wrist: .init(0, 0))
    }
    func run(_ kind: MoveKind, _ poses: [Pose?], every step: Double = 0.4) -> Int {
        var c = RepCounter(kind: kind), now = t
        for p in poses { c.see(p, now: now); now += step }
        return c.count
    }
    func testRealRepsCount() {
        XCTAssertEqual(run(.squats, (0..<5).flatMap { _ in [squat(160), squat(125), squat(90), squat(125)] } + [squat(160)]), 5)
        XCTAssertEqual(run(.pushups, (0..<4).flatMap { _ in [pushup(0), pushup(0.5), pushup(1), pushup(0.5)] } + [pushup(0)]), 4)
    }
    func testFakeRepsDoNot() {
        XCTAssertEqual(run(.squats, Array(repeating: squat(160), count: 50)), 0, "standing still")
        XCTAssertEqual(run(.squats, (0..<20).flatMap { _ in [squat(160), squat(120)] }), 0, "half squats")
        XCTAssertEqual(run(.squats, (0..<20).flatMap { _ in [squat(160), squat(90)] }, every: 0.05), 0, "camera flicker")
        XCTAssertEqual(run(.squats, [squat(90), squat(160)]), 0, "starting at the bottom")
        XCTAssertEqual(run(.squats, [squat(160), squat(90), nil, nil, nil, nil, nil, squat(160)]), 0, "leaving the picture")
        XCTAssertEqual(run(.squats, (0..<9).flatMap { _ in [pushup(0), pushup(1)] }), 0, "wrong exercise")
        let standing = { (bend: Double) in Pose(shoulder: .init(0, 260), hip: .init(0, 160), ankle: .init(0, 0),
                                                elbow: .init(-50 * bend, 210), wrist: .init(0, 160)) }
        XCTAssertEqual(run(.pushups, (0..<9).flatMap { _ in [standing(0), standing(1)] }), 0, "bending arms while standing")
    }
}
