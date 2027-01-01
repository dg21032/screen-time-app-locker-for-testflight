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
    func open(_ name: String) {
        let button = app.buttons["open \(name)"]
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
        launch(); open("Waiting")
        XCTAssertTrue(app.descendants(matching: .any)["quote"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Continue"].exists)
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 12))
        sleep(4)
        XCTAssertTrue(app.buttons["Continue"].exists, "stays until you tap it")
        app.buttons["Continue"].tap()
        expectOpened("Waiting")
    }
    func testLeavingAfterTheTimerEndsStillCancels() {
        launch(); open("Waiting")
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 12))
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssertTrue(app.alerts["Challenge cancelled"].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        expectNothingOpen()
    }
    func finishTimer() {
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 20))
        app.buttons["Continue"].tap()
    }
    func testLeavingCancelsTheTimer() {
        launch(); open("Waiting")
        XCUIDevice.shared.press(.home)
        sleep(8) // longer than the timer
        app.activate()
        XCTAssertTrue(app.alerts["Challenge cancelled"].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        expectNothingOpen()
    }
    func testNeverMindKeepsItLocked() {
        launch(); open("Waiting")
        app.buttons["Never mind"].tap()
        expectNothingOpen()
    }

    func testOpensRunOutAndCannotBeRaisedFreely() {
        launch()
        for left in [2, 1, 0] {
            open("Waiting"); finishTimer(); expectOpened("Waiting")
            app.buttons["Lock it now"].tap()
            XCTAssertTrue(app.buttons["Waiting, Locked, \(left) of 3 opens left today"].waitForExistence(timeout: 5), app.debugDescription)
        }
        XCTAssertFalse(app.buttons["open Waiting"].exists)
        card("Waiting").tap()
        XCTAssertFalse(app.buttons["Edit"].exists, "no free editing")
        app.buttons["Change this lock"].tap()
        finishTimer()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5), "after the wait")
        app.buttons["Edit"].tap()
        XCTAssertTrue(app.staticTexts["3 opens a day"].waitForExistence(timeout: 5))
        let warning = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'ends your run'")).firstMatch
        XCTAssertFalse(warning.exists)
        let more = app.buttons["More, 3 opens a day"]
        // Clear of the save bar, which counts as tappable through. Dragged by the edge, because the middle would turn the wheels.
        let bar = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'You can save once'")).firstMatch
        for _ in 0..<5 where more.frame.maxY > bar.frame.minY - 60 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.55)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.35)))
        }
        more.tap()
        XCTAssertTrue(app.staticTexts["4 opens a day"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(warning.waitForExistence(timeout: 5), "says so before saving")
    }

    func testChangingAMathLockIsOnlyATimer() {
        launch()
        for _ in 0..<4 where !card("Numbers").isHittable { app.swipeUp() }
        card("Numbers").tap()
        app.buttons["Change this lock"].tap()
        finishTimer()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5), "no math first")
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
        launch(); open("Numbers")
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
        waitForExpectations(timeout: 40) { if $0 != nil { XCTFail("stuck on \(ready.label)") } }
        if !ready.isHittable { app.swipeUp() }
        ready.tap()
    }
    func testLearningRejectsNonsenseAndThenOpens() {
        launch("-tutor"); open("Lesson")
        startQuestion()
        XCTAssertFalse(app.staticTexts["Why the sky is blue"].exists, "the lesson is hidden")
        app.textViews["answer"].typeText("idk lol")
        XCTAssertFalse(app.buttons["submit"].isEnabled, "too short to check")
        XCTAssertEqual(app.buttons["submit"].label, "3 more words")
        app.buttons["different"].tap()
        XCTAssertTrue(app.staticTexts["Why does the sky turn red at sunset?"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["submit"].label, "5 more words", "starts with an empty box")
        answer("Blue light has a short wavelength, so it bounces around and reaches your eyes")
        XCTAssertTrue(app.staticTexts["hint"].label.contains("your own words"))
        answer("The ocean is reflected upward and that paints everything above us")
        XCTAssertTrue(app.staticTexts["Not quite"].waitForExistence(timeout: 5))
        app.buttons["Try a new lesson"].tap()
        startQuestion()
        answer("It has something to do with the wavelength of the light")
        XCTAssertTrue(app.staticTexts["hint"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["hint"].label.hasPrefix("Almost."), "half right gets another try")
        answer("Tiny gas particles scatter blue much more strongly than they do red")
        XCTAssertTrue(app.staticTexts["Correct"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["New badge: First step"].exists)
        app.buttons["Finish"].tap()
        expectOpened("Lesson")
        app.tabBars.buttons["Learn"].tap()
        XCTAssertTrue(app.staticTexts["10 points"].waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Notebook'")).firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Why the sky is blue'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Tiny gas particles scatter blue much more strongly than they do red"].waitForExistence(timeout: 5), "keeps your own words")
        app.buttons["Star"].tap()
        XCTAssertTrue(app.buttons["Unstar"].waitForExistence(timeout: 5))
    }
    func tapLabel(_ text: String, _ line: UInt = #line) {
        let button = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        for _ in 0..<6 where !(button.exists && button.isHittable) { app.swipeUp() }
        XCTAssertTrue(button.exists, app.debugDescription, line: line)
        button.tap()
    }
    func testBrowsingCoursesAndChoosingALevel() {
        launch("-tutor")
        app.tabBars.buttons["Learn"].tap()
        XCTAssertTrue(app.staticTexts["Newcomer"].waitForExistence(timeout: 5))
        tapLabel("Nature"); tapLabel("Oceans"); tapLabel("Coral reefs")
        XCTAssertTrue(app.navigationBars["Coral reefs"].waitForExistence(timeout: 5))
        app.buttons["I already know the basics"].tap()
        app.buttons["Start at Advanced"].tap()
        XCTAssertTrue(app.staticTexts["Advanced"].waitForExistence(timeout: 5))
        app.buttons["Next lesson"].tap()
        XCTAssertTrue(app.buttons["ready"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["pick lesson"].label, "Coral reefs")
        XCTAssertTrue(app.staticTexts["Advanced"].exists)
        app.buttons["Stop practising"].tap()
        XCTAssertTrue(app.navigationBars["Coral reefs"].waitForExistence(timeout: 5), "returns to the same page")
    }
    func testSearchTeachesAnyTopicAndBadgesOpen() {
        launch("-tutor")
        app.tabBars.buttons["Learn"].tap()
        tapLabel("Achievements")
        XCTAssertTrue(app.staticTexts["Ranks"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        let search = app.searchFields.firstMatch
        if !search.waitForExistence(timeout: 3) { app.swipeDown() }
        search.tap(); search.typeText("Falconry")
        tapLabel("Start a lesson")
        XCTAssertTrue(app.buttons["ready"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["pick lesson"].label, "Falconry")
    }
    func testTheLockedAppsButtonGoesStraightToTheChallenge() {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "app", "-tapped"]
        app.launch()
        XCTAssertTrue(app.staticTexts["problem"].waitForExistence(timeout: 20), app.debugDescription)
        app.terminate()
        launch() // Holdfast is already on screen, as in Split View
        XCTAssertFalse(app.staticTexts["problem"].exists)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), .init("holdfast.demo.tap" as CFString), nil, nil, true)
        XCTAssertTrue(app.staticTexts["problem"].waitForExistence(timeout: 15), app.debugDescription)
    }
    /// Turning the phone changes the page from one column to two, like opening an iPhone Duo.
    func testChangingShapeKeepsWhatYouWereDoing() {
        launch(); open("Numbers")
        let field = app.textFields["number"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText("7")
        let problem = app.staticTexts["problem"].label
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertEqual(app.staticTexts["problem"].label, problem)
        XCTAssertEqual(field.value as? String, "7")
        XCTAssertGreaterThan(field.frame.minX, app.staticTexts["problem"].frame.minX + 100, "side by side")
        for look in ["math"] { let a = XCTAttachment(screenshot: app.screenshot()); a.name = look; a.lifetime = .keepAlways; add(a) }
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertEqual(field.value as? String, "7")
        app.buttons["Never mind"].tap()
        expectNothingOpen()
    }
    func testFocusShutsEverything() {
        launch()
        tapLabel("Start a focus session")
        XCTAssertTrue(app.buttons["Start focus"].waitForExistence(timeout: 5))
        app.buttons["Start focus"].tap()
        XCTAssertTrue(app.staticTexts["Focus is on"].waitForExistence(timeout: 5))
        for name in ["Waiting", "Numbers", "Lesson", "Squats"] { XCTAssertFalse(app.buttons["open \(name)"].exists, name) }
        app.swipeDown()
        card("Waiting").tap()
        XCTAssertTrue(app.staticTexts["You can change or delete it after focus."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Change this lock"].exists)
        // Closing the app doesn't end it.
        app.terminate()
        app.launchArguments += ["-keep"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Focus is on"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["open Waiting"].exists)
    }
    func testSettingsChangeTheLookAndProfile() {
        launch()
        app.buttons["Settings"].tap()
        let name = app.textFields["profile name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Dark"].isSelected, "nobody's look changes by itself")
        name.tap(); name.typeText("Sam\n")
        for look in ["Light", "Afternoon", "Automatic", "Afternoon"] {
            app.buttons[look].tap()
            XCTAssertTrue(app.buttons[look].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons[look].isSelected, "still open after changing to \(look)")
        }
        let reminder = app.switches["Daily reminder"]
        for _ in 0..<4 where !(reminder.exists && reminder.isHittable) { app.swipeUp() }
        reminder.switches.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Remind me at"].waitForExistence(timeout: 5) || app.datePickers.firstMatch.exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(card("Waiting").waitForExistence(timeout: 5))
        // Both are still there after a restart.
        app.terminate()
        app.launchArguments += ["-keep"]
        app.launch()
        XCTAssertTrue(card("Waiting").waitForExistence(timeout: 20))
        app.tabBars.buttons["Learn"].tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Afternoon"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Afternoon"].isSelected)
        XCTAssertEqual(name.value as? String, "Sam")
        // A challenge still works in the new look.
        app.buttons["Done"].tap()
        app.tabBars.buttons["Locks"].tap()
        open("Waiting")
        finishTimer()
        expectOpened("Waiting")
    }
    func testStudyingYourOwnNotes() {
        launch("-tutor", "-notes"); open("Lesson")
        app.buttons["pick lesson"].tap()
        tapLabel("Biology chapter 4")
        startQuestion()
        XCTAssertEqual(app.buttons["pick lesson"].label, "Biology chapter 4")
        answer("Tiny organs called mitochondria scatter energy around the cell") // the test tutor accepts "scatter"
        XCTAssertTrue(app.staticTexts["Correct"].waitForExistence(timeout: 5))
        app.buttons["Finish"].tap()
        expectOpened("Lesson")
        app.tabBars.buttons["Learn"].tap()
        tapLabel("Biology chapter 4")
        XCTAssertTrue(app.staticTexts["What you've learned"].waitForExistence(timeout: 5))
        tapLabel("Read your notes")
        XCTAssertTrue(app.staticTexts["Part 1"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        tapLabel("Delete these notes")
        app.buttons["Delete notes"].tap()
        // The finished lesson keeps its topic, so look for the empty notes card instead.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Studying for something?'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Delete these notes"].exists)
    }
    func testNotesReaderReadsPDFsScansAndPhotos() {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "notes-read"]
        app.launch()
        let result = app.staticTexts["result"]
        XCTAssertTrue(result.waitForExistence(timeout: 20))
        expectation(for: NSPredicate(format: "label != 'Reading'"), evaluatedWith: result)
        waitForExpectations(timeout: 60)
        for word in ["mitochondria", "ribosomes", "membranes"] { XCTAssertTrue(result.label.contains(word), result.label) }
    }
    func testPickingAnotherLessonStartsRightAway() {
        launch("-tutor"); open("Lesson")
        XCTAssertTrue(app.buttons["ready"].waitForExistence(timeout: 10))
        app.buttons["pick lesson"].tap()
        XCTAssertTrue(app.navigationBars["Pick a lesson"].waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        search.tap(); search.typeText("Falconry")
        tapLabel("Falconry")
        XCTAssertTrue(app.buttons["ready"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["pick lesson"].label, "Falconry")
        XCTAssertFalse(app.buttons["ready"].isEnabled, "the new lesson has to be read too")
        app.buttons["Never mind"].tap()
        expectNothingOpen()
        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(app.staticTexts["Recent"].waitForExistence(timeout: 5))
    }
    func testMissingCameraOrAIMeansHardMathNotAFreePass() {
        launch()
        for name in ["Lesson", "Squats"] {
            open(name)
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
        XCTAssertTrue(app.staticTexts["On track"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Opens left today"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Friends"].tap()
        XCTAssertTrue(app.buttons["Connect Game Center"].waitForExistence(timeout: 5), "nothing is shared until you ask")
        app.tabBars.buttons["Train"].tap()
        app.buttons["5 problems"].tap()
        XCTAssertTrue(app.buttons["Stop practising"].waitForExistence(timeout: 5))
        app.buttons["Stop practising"].tap()
        XCTAssertTrue(app.buttons["5 problems"].waitForExistence(timeout: 5), "returns to the same tab")
        app.tabBars.buttons["Locks"].tap()
        expectNothingOpen()
    }
    func testFreePlanOffersProWhereItEnds() {
        launch("-free", "-tutor")
        func expectPro(_ title: String, _ line: UInt = #line) {
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5), app.debugDescription, line: line)
            app.buttons["Not now"].tap()
        }
        let more = app.buttons["Lock more apps"]
        for _ in 0..<4 where !more.isHittable { app.swipeUp() }
        more.tap(); expectPro("Lock as much as you want")
        app.tabBars.buttons["Train"].tap()
        app.buttons["5 squats"].tap(); expectPro("Squats and push-ups")
        app.buttons["Settings"].tap()
        app.buttons["Afternoon"].tap(); expectPro("More looks")
        XCTAssertTrue(app.buttons["Dark"].isSelected)
        app.buttons["Done"].tap()
        app.tabBars.buttons["Learn"].tap()
        XCTAssertFalse(app.staticTexts["Newcomer"].exists, "ranks are part of Pro")
        app.buttons["Teach me something"].tap()
        XCTAssertTrue(app.buttons["ready"].waitForExistence(timeout: 10), "random lessons are free")
        app.buttons["pick lesson"].tap()
        tapLabel("Your current course"); expectPro("Pick what you learn")
        app.buttons["Cancel"].tap()
        app.buttons["Stop practising"].tap()
        // Buying it opens everything up.
        tapLabel("Achievements")
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["buy"].label, "Start 7 free days")
        app.buttons["buy"].tap()
        XCTAssertTrue(app.staticTexts["Newcomer"].waitForExistence(timeout: 5))
        tapLabel("Achievements")
        XCTAssertTrue(app.staticTexts["Ranks"].waitForExistence(timeout: 5))
    }
    /// Locks made in the one test build that offered ads still have a way to open.
    func testAnAdLockTurnsIntoMathWithoutAds() {
        launch("-ads"); open("Videos")
        let swap = app.buttons["Do 10 hard math problems instead"]
        XCTAssertTrue(swap.waitForExistence(timeout: 8))
        swap.tap()
        XCTAssertTrue(app.staticTexts["score"].waitForExistence(timeout: 5))
        app.buttons["Never mind"].tap()
        expectNothingOpen()
    }
    func testEditorOffersEveryChallenge() {
        launch()
        let more = app.buttons["Lock more apps"]
        for _ in 0..<4 where !more.isHittable { app.swipeUp() }
        more.tap()
        for (way, expected) in [("Math", "5 correct answers"), ("Learn", "3 correct answers"), ("Move", "10 squats")] {
            app.buttons["way \(way)"].tap()
            XCTAssertTrue(app.staticTexts[expected].waitForExistence(timeout: 5), way)
        }
        XCTAssertFalse(app.buttons["way Ads"].exists, "no ads in this version")
        app.buttons["way Learn"].tap()
        tapLabel("Current course")
        XCTAssertTrue(app.navigationBars["Learn about"].waitForExistence(timeout: 5))
        app.buttons["Anything in Science, at random"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Topic' AND label CONTAINS 'Science'")).firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["Save"].isEnabled, "nothing chosen to lock yet")
    }
}
