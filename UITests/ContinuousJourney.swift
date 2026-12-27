import XCTest

/// Markers identify real device frames in the optional simulator recording.
/// They never drive the UI or provide answers to the app.
func markFrame(_ name: String) {
    print("FRAME \(Date().timeIntervalSince1970) \(name)")
}

final class ContinuousJourney: XCTestCase {
    private let app = XCUIApplication()

    private func launch(large: Bool = false) {
        continueAfterFailure = false
        app.launchEnvironment["ECHO_TEST_ID"] = UUID().uuidString
        if large { app.launchArguments = ["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryXXL"] }
        app.launch()
        XCTAssertTrue(app.buttons["home.new"].waitForExistence(timeout:30))
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout:18),id,file:file,line:line)
        if !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isEnabled,id,file:file,line:line)
        markFrame("tap." + id)
        button.tap()
    }

    private func check(_ id: String, _ value: String, file: StaticString = #filePath,line: UInt = #line) {
        let condition = NSPredicate(format:"exists == true AND label CONTAINS %@",value)
        let test = XCTNSPredicateExpectation(predicate:condition,object:app.staticTexts[id])
        XCTAssertEqual(XCTWaiter.wait(for:[test],timeout:18),.completed,id,file:file,line:line)
    }

    private func capture(_ id: String) {
        markFrame(id)
        let shot = XCTAttachment(screenshot:app.screenshot())
        shot.name = id
        shot.lifetime = .keepAlways
        add(shot)
    }

    override func tearDown() {
        if (testRun?.failureCount ?? 0) > 0 {
            capture("continuous-failure")
            add(XCTAttachment(string:app.debugDescription))
        }
        super.tearDown()
    }

    func testExampleRound() {
        launch()
        markFrame("home.start")
        tap("home.sample")
        XCTAssertTrue(app.buttons["line.river"].waitForExistence(timeout:15))
        capture("80-sample")
        tap("line.river")
        check("meaning.bank.shore","河岸")
        capture("81-shore")
        tap("sample.collect")
        XCTAssertTrue(app.buttons["sample.book"].waitForExistence(timeout:15))
        tap("line.money")
        check("meaning.bank.finance","银行")
        capture("82-finance")
        tap("sample.collect")
        tap("sample.book")
        check("book.count","2 个词义")
        check("book.count","2 处原文")
        capture("83-pair")
        tap("book.today")
        check("review.count","2")
        capture("84-today")
        tap("review.start")
        check("study.source","bank")
        let river = app.staticTexts["study.source"].label.contains("river")
        let correct = river ? "shore" : "finance"
        let other = river ? "finance" : "shore"
        let rightGloss = river ? "河岸" : "银行"
        let wrongGloss = river ? "银行" : "河岸"
        capture("85-question")
        tap("choice.bank." + other)
        check("quiz.picked",wrongGloss)
        check("quiz.meaning",rightGloss)
        capture("86-miss")
        tap("quiz.origin")
        check("original.focus","bank")
        check("original.version","V1")
        capture("87-original")
        tap("original.done")
        tap("study.retry")
        tap("choice.bank." + correct)
        check("quiz.result","加练通过")
        capture("88-fixed")
        tap("study.nextCard")
        check("study.source",river ? "money" : "river")
        capture("89-another")
        tap("choice.bank." + other)
        check("quiz.meaning",wrongGloss)
        check("quiz.result","独立答对")
        tap("study.nextCard")
        check("review.count","0")
        check("drill.count","1")
        capture("90-done")
        print("PROBE PATH two bank senses, wrong answer, original, corrected retry, next sense, no duplicate credit")
        app.terminate()
        app.launch()
        let tab = app.tabBars.buttons["生词本"]
        XCTAssertTrue(tab.waitForExistence(timeout:25))
        tab.tap()
        let search = app.textFields["search.input"]
        XCTAssertTrue(search.waitForExistence(timeout:16))
        search.tap()
        search.typeText("missingword")
        check("search.empty","没有匹配")
        capture("91-empty")
        tap("search.reset")
        XCTAssertTrue(app.buttons["origin.bank.finance.0"].waitForExistence(timeout:16))
        tap("book.today")
        check("review.count","0")
        check("drill.count","1")
        print("PROBE RELOAD search recovery and both first answers survive relaunch")
    }

    func testLargerTextAndUndo() {
        launch(large:true)
        let heading = app.staticTexts["home.brand"]
        XCTAssertTrue(heading.waitForExistence(timeout:12))
        print("PROBE LARGE title height \(heading.frame.height)")
        capture("92-large")
        tap("home.new")
        let body = app.textViews["editor.text"]
        XCTAssertTrue(body.waitForExistence(timeout:14))
        let draft = "Meet me at the bank."
        body.tap()
        body.typeText(draft)
        tap("editor.clear")
        XCTAssertFalse(app.buttons["editor.save"].isEnabled)
        tap("editor.cancel")
        let keep = app.alerts.buttons.matching(NSPredicate(format:"identifier == 'editor.keep' OR label == '继续编辑'")).firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout:12))
        keep.tap()
        tap("editor.undo")
        XCTAssertEqual(body.value as? String,draft)
        capture("93-restored")
        tap("editor.save")
        check("reader.info","V1")
        XCTAssertTrue(app.buttons["token.0.4"].waitForExistence(timeout:15))
        print("PROBE UNDO typing, clear, cancel discard, undo and save")
    }
}
