import XCTest

/// Drives the real app in a simulator with sample locks. Screen Time itself only works on a phone.
final class HoldfastUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() { continueAfterFailure = false }

    func launch(_ extra: String...) {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "app"] + extra
        app.launch()
        XCTAssertTrue(card("Waiting").waitForExistence(timeout: 20), app.debugDescription)
    }
    /// A lock's name and status read as one button.
    func card(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch
    }
    /// Locks are listed in the order Waiting, Numbers, Lesson, Squats.
    func open(_ index: Int) {
        let buttons = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Open,' OR label BEGINSWITH 'Open\n'"))
        let button = buttons.element(boundBy: index)
        XCTAssertTrue(button.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<4 where !button.isHittable { app.swipeUp() }
        button.tap()
        XCTAssertTrue(app.buttons["Never mind"].waitForExistence(timeout: 5))
    }
    func expectOpened(_ name: String, _ line: UInt = #line) {
        XCTAssertTrue(app.alerts["\(name) is open"].waitForExistence(timeout: 12), app.debugDescription, line: line)
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["Lock it now"].waitForExistence(timeout: 5), line: line)
    }
    func expectNothingOpen(_ line: UInt = #line) {
        XCTAssertTrue(card("Waiting").waitForExistence(timeout: 5), line: line)
        XCTAssertFalse(app.buttons["Lock it now"].exists, line: line)
    }

    func testTimerOpensTheLock() {
        launch(); open(0); expectOpened("Waiting")
    }
    func testLeavingCancelsTheTimer() {
        launch(); open(0)
        XCUIDevice.shared.press(.home)
        sleep(8) // longer than the timer
        app.activate()
        XCTAssertTrue(app.alerts["Challenge cancelled"].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        expectNothingOpen()
    }
    func testNeverMindKeepsItLocked() {
        launch(); open(0)
        app.buttons["Never mind"].tap()
        expectNothingOpen()
    }

    func solve() -> Int {
        let text = app.staticTexts["problem"].label
        let n = text.split { !$0.isNumber }.map { Int($0)! }
        return text.contains("×") ? n[0] * n[1] : text.contains("+") ? n[0] + n[1] : n[0] - n[1]
    }
    func type(_ n: Int) {
        app.textFields["number"].tap()
        app.textFields["number"].typeText("\(n)")
        app.buttons["check"].tap()
    }
    func testMathNeedsRightAnswers() {
        launch(); open(1)
        type(solve())
        XCTAssertEqual(app.staticTexts["score"].label, "1 of 2 correct")
        let missed = app.staticTexts["problem"].label
        type(solve() + 1)
        XCTAssertEqual(app.staticTexts["score"].label, "0 of 2 correct")
        XCTAssertNotEqual(app.staticTexts["problem"].label, missed)
        app.textFields["number"].typeText("5")
        XCTAssertFalse(app.buttons["check"].isEnabled, "no quick second guess")
        app.textFields["number"].typeText(XCUIKeyboardKey.delete.rawValue)
        sleep(9)
        type(solve()); type(solve())
        expectOpened("Numbers")
    }

    func answer(_ text: String) {
        let box = app.textViews["answer"]
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        box.tap()
        if let old = box.value as? String, !old.isEmpty { box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) }
        box.typeText(text)
        app.buttons["submit"].tap()
    }
    func startQuestion() {
        let ready = app.buttons["ready"]
        XCTAssertTrue(ready.waitForExistence(timeout: 10))
        XCTAssertFalse(ready.isEnabled, "the lesson has to be read first")
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: ready)
        waitForExpectations(timeout: 25)
        if !ready.isHittable { app.swipeUp() }
        ready.tap()
    }
    func testLearningRejectsNonsenseAndThenOpens() {
        launch("-tutor"); open(2)
        startQuestion()
        XCTAssertFalse(app.staticTexts["Why the sky is blue"].exists, "the lesson is hidden")
        answer("idk lol")
        XCTAssertTrue(app.staticTexts["hint"].label.contains("at least 8 words"))
        answer("Blue light has a short wavelength, so it bounces around and reaches your eyes")
        XCTAssertTrue(app.staticTexts["hint"].label.contains("your own words"))
        answer("The ocean is reflected upward and that paints everything above us")
        XCTAssertTrue(app.staticTexts["Not quite"].waitForExistence(timeout: 5))
        app.buttons["Try a new lesson"].tap()
        startQuestion()
        answer("Tiny gas particles scatter blue much more strongly than they do red")
        XCTAssertTrue(app.staticTexts["Correct"].waitForExistence(timeout: 5))
        app.buttons["Finish"].tap()
        expectOpened("Lesson")
        app.tabBars.buttons["Learn"].tap()
        XCTAssertTrue(app.staticTexts["Why the sky is blue"].waitForExistence(timeout: 5))
    }
    func testMissingCameraOrAIMeansHardMathNotAFreePass() {
        launch()
        for index in [2, 3] {
            open(index)
            let swap = app.buttons["Do 10 hard math problems instead"]
            XCTAssertTrue(swap.waitForExistence(timeout: 10), app.debugDescription)
            swap.tap()
            XCTAssertTrue(app.staticTexts["score"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["score"].label, "0 of 10 correct")
            app.buttons["Never mind"].tap()
            expectNothingOpen()
        }
    }
    func testTabsAndPractice() {
        launch()
        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(app.staticTexts["Daily goal"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Train"].tap()
        app.buttons["5 problems"].tap()
        XCTAssertTrue(app.buttons["Stop practising"].waitForExistence(timeout: 5))
        app.buttons["Stop practising"].tap()
        XCTAssertTrue(app.buttons["5 problems"].waitForExistence(timeout: 5), "returns to the same tab")
        app.tabBars.buttons["Locks"].tap()
        expectNothingOpen()
    }
    func testEditorOffersEveryChallenge() {
        launch()
        let more = app.buttons["Lock more apps"]
        for _ in 0..<4 where !more.isHittable { app.swipeUp() }
        more.tap()
        for (way, expected) in [("Math", "5 correct answers"), ("Learn", "3 correct answers"), ("Move", "10 squats")] {
            app.buttons[way].tap()
            XCTAssertTrue(app.staticTexts[expected].waitForExistence(timeout: 5), way)
        }
        XCTAssertFalse(app.buttons["Save"].isEnabled, "nothing chosen to lock yet")
    }
}
