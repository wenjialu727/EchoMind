import XCTest

final class PlanJourney: XCTestCase {
    private let app = XCUIApplication()

    private func capture(_ name: String) {
        markFrame(name)
        let shot = XCTAttachment(screenshot:app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    override func tearDown() {
        if (testRun?.failureCount ?? 0) > 0 {
            capture("plan-failure")
            add(XCTAttachment(string:app.debugDescription))
        }
        super.tearDown()
    }

    private func tap(_ id: String,file: StaticString = #filePath,line: UInt = #line) {
        let button = app.buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout:18),id,file:file,line:line)
        if !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isEnabled,id,file:file,line:line)
        button.tap()
    }

    private func check(_ id: String,_ text: String,file: StaticString = #filePath,line: UInt = #line) {
        let label = app.staticTexts[id]
        let predicate = NSPredicate(format:"exists == true AND label CONTAINS %@",text)
        let result = XCTNSPredicateExpectation(predicate:predicate,object:label)
        XCTAssertEqual(XCTWaiter.wait(for:[result],timeout:14),.completed,"\(id) expected \(text)",file:file,line:line)
    }

    private func review() {
        let tab = app.tabBars.buttons["复习"]
        XCTAssertTrue(tab.waitForExistence(timeout:25))
        tab.tap()
    }

    func testPracticeExposure() {
        continueAfterFailure = false
        app.launchEnvironment["ECHO_TEST_ID"] = UUID().uuidString
        app.launch()
        tap("home.sample")
        tap("line.river")
        tap("sample.collect")
        tap("sample.book")
        tap("book.today")
        tap("review.start")
        check("study.source","river")
        tap("quiz.done")
        tap("drill.spelling")
        XCTAssertTrue(app.textFields["spell.input"].waitForExistence(timeout:12))
        capture("90-practice-preview")
        tap("quiz.done")
        app.terminate()
        app.launch()
        review()
        check("review.count","1")
        tap("review.start")
        check("study.seen","不计独立答对")
        capture("91-return-after-practice")
        tap("choice.bank.shore")
        check("quiz.result","揭晓后答对")
        capture("92-exposure-result")
        print("PROBE EXPOSURE opening spelling practice affected the resumed choice after relaunch")
    }

    func testGiveUpAndContinue() {
        continueAfterFailure = false
        app.launchEnvironment["ECHO_TEST_ID"] = UUID().uuidString
        app.launch()
        tap("home.sample")
        tap("line.river")
        tap("sample.collect")
        tap("line.money")
        tap("sample.collect")
        tap("sample.book")
        tap("book.today")
        tap("review.start")
        check("study.source","bank")
        let sentence = app.staticTexts["study.source"].label
        tap("quiz.done")
        check("review.count","2")
        tap("review.start")
        check("study.source",sentence)
        tap("study.hint")
        capture("53-hint-before-give-up")
        tap("study.giveUp")
        check("quiz.result","未掌握")
        capture("54-unanswered")
        XCTAssertFalse(app.staticTexts["quiz.picked"].exists)
        tap("study.nextCard")
        check("study.source",sentence.contains("river") ? "money" : "river")
        tap("study.giveUp")
        check("quiz.result","未掌握")
        tap("study.nextCard")
        check("review.count","0")
        check("drill.count","0")
        tap("drill.spelling")
        XCTAssertTrue(app.textFields["spell.input"].waitForExistence(timeout:12))
        XCTAssertFalse(app.buttons["spell.submit"].isEnabled)
        capture("55-blank-spelling")
        tap("study.giveUp")
        check("quiz.result","未掌握")
        XCTAssertFalse(app.staticTexts["quiz.picked"].exists)
        tap("quiz.done")
        check("review.count","0")
        check("drill.count","1")
    }

    func testDailyStudy() {
        continueAfterFailure = false
        app.launchEnvironment["ECHO_TEST_ID"] = UUID().uuidString
        app.launch()
        tap("home.new")
        let input = app.textViews["editor.text"]
        XCTAssertTrue(input.waitForExistence(timeout:12))
        input.tap()
        input.typeText("My address changed.")
        tap("editor.save")
        tap("token.0.1")
        tap("sense.address.place")
        tap("sense.save")
        check("reader.notice","地址")
        review()
        tap("plan.open")
        tap("plan.combined")
        tap("limit.5")
        check("plan.limit","5")
        capture("40-plan")
        tap("plan.save")
        check("review.count","5")
        check("study.next","生词本 + 词书")
        capture("41-agenda")
        tap("review.start")
        check("study.term","address")
        capture("42-linked")
        tap("study.reveal")
        check("study.meaning","地址")
        capture("43-rating")
        tap("rate.unknown")
        check("quiz.result","不认识")
        capture("44-weak")
        tap("study.retry")
        XCTAssertTrue(app.buttons["choice.address.place"].waitForExistence(timeout:12))
        capture("45-retry")
        tap("choice.address.place")
        check("quiz.result","加练通过")
        tap("quiz.done")
        check("review.count","4")
        check("drill.count","1")
        capture("46-stats")
        tap("review.start")
        check("study.term","hypothesis")
        tap("study.reveal")
        check("study.meaning","假设")
        app.terminate()
        app.launch()
        review()
        check("review.count","4")
        XCTAssertTrue(app.buttons["review.start"].label.contains("继续"))
        capture("47-resume")
        tap("review.start")
        check("study.term","hypothesis")
        check("study.meaning","假设")
        capture("48-restored")
        tap("rate.known")
        check("quiz.result","认识")
        tap("quiz.done")
        check("review.count","3")
        tap("drill.spelling")
        tap("study.hint")
        check("study.hintText","h")
        capture("49-spell")
        let spelling = app.textFields["spell.input"]
        XCTAssertTrue(spelling.waitForExistence(timeout:12))
        spelling.tap()
        spelling.typeText("Hypothesis\n")
        check("quiz.result","加练通过")
        capture("50-spelled")
        tap("quiz.done")
        check("review.count","3")
        tap("library.open")
        check("library.count","已接触 2")
        capture("51-books")
        tap("library.done")
        tap("plan.open")
        tap("plan.advanced")
        tap("plan.save")
        check("review.count","3")
        check("study.coverage","已接触 1")
        capture("52-switched")
        print("PROBE DAILY two unique introductions, one linked meaning, recovery, correction, spelling and book switch")
    }
}
