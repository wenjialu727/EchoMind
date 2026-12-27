import XCTest

final class LearningJourney: XCTestCase {
    private let app = XCUIApplication()

    private func capture(_ name: String) {
        markFrame(name)
        let attachment = XCTAttachment(screenshot:app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    override func tearDown() {
        if (testRun?.failureCount ?? 0) > 0 {
            capture("failure")
            add(XCTAttachment(string:app.debugDescription))
        }
        super.tearDown()
    }

    private func press(_ target: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(target.waitForExistence(timeout:15), file:file, line:line)
        if !target.isHittable { app.swipeUp() }
        XCTAssertTrue(target.isEnabled, file:file, line:line)
        target.tap()
    }

    private func button(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        press(app.buttons[name],file:file,line:line)
    }

    private func check(_ key: String, _ fragment: String, file: StaticString = #filePath, line: UInt = #line) {
        let item = app.staticTexts[key]
        let matches = NSPredicate(format:"exists == true AND label CONTAINS %@",fragment)
        let expected = XCTNSPredicateExpectation(predicate:matches,object:item)
        XCTAssertEqual(XCTWaiter.wait(for:[expected],timeout:12),.completed, "\(key) expected \(fragment)", file:file,line:line)
    }

    func testLearningJourney() {
        continueAfterFailure = false
        let run = UUID().uuidString
        app.launchEnvironment["ECHO_TEST_ID"] = run
        app.launch()
        XCTAssertTrue(app.buttons["home.new"].waitForExistence(timeout:20))
        capture("10-home")
        button("home.new")
        let editor = app.textViews["editor.text"]
        XCTAssertTrue(editor.waitForExistence(timeout:10))
        let fixture = "We see the river bank. Planes take off now."
        // Exercise Apple's PasteButton with the fixed simulator clipboard. Record fallback distinctly.
        let paste = app.buttons["editor.paste"]
        if paste.exists && paste.isEnabled && paste.isHittable {
            paste.tap()
            let pasted = XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@",fixture),object:editor)
            _ = XCTWaiter.wait(for:[pasted],timeout:4)
        }
        if (editor.value as? String) == fixture {
            print("PROBE INPUT clipboard verified")
        } else if (editor.value as? String ?? "").isEmpty {
            print("PROBE INPUT typing fallback")
            editor.tap()
            editor.typeText(fixture)
        }
        XCTAssertEqual(editor.value as? String,fixture)
        capture("11-editor")
        button("editor.save")
        check("reader.info","V1")
        capture("12-reading")
        button("token.0.4")
        button("sense.bank.shore")
        capture("13-meaning")
        button("sense.save")
        check("reader.notice","河岸")
        button("reader.phrase")
        button("token.1.1")
        button("token.1.2")
        button("sense.take-off.flight")
        button("sense.save")
        check("reader.notice","起飞")
        check("reader.info","2 处收藏")
        capture("14-marked")
        button("reader.edit")
        button("editor.clear")
        editor.tap()
        editor.typeText("The flight was delayed.")
        button("editor.save")
        check("reader.info","V2")
        capture("15-edited")

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["home.recent"].waitForExistence(timeout:20))
        press(app.tabBars.buttons["生词本"])
        XCTAssertTrue(app.buttons["origin.take-off.flight.0"].waitForExistence(timeout:10))
        capture("16-book")
        button("origin.take-off.flight.0")
        check("original.version","V1")
        check("original.version","V2")
        check("original.focus","take off")
        capture("17-source")
        button("original.done")
        press(app.tabBars.buttons["复习"])
        check("review.count","2")
        button("review.start")
        XCTAssertTrue(app.buttons["choice.take-off.flight"].waitForExistence(timeout:10))
        capture("18-quiz")
        button("choice.take-off.flight")
        check("quiz.meaning","起飞")
        capture("19-answer")
        button("quiz.done")
        check("review.count","1")
        app.terminate()
        app.launch()
        press(app.tabBars.buttons["复习"])
        check("review.count","1")
        capture("20-progress")
        button("review.start")
        button("choice.bank.finance")
        check("quiz.meaning","河岸")
        check("quiz.picked","银行")
        capture("21-correction")
        button("quiz.done")
        check("review.count","0")
        capture("22-finished")
    }
}
