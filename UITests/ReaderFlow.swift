import XCTest

final class ReaderFlow: XCTestCase {
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testFourMeaningsAndReturn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["ECHO_TEST_ID"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.buttons["home.sample"].waitForExistence(timeout: 18))
        app.buttons["home.sample"].tap()
        XCTAssertTrue(app.buttons["line.river"].waitForExistence(timeout: 12))
        capture(app, "01-reader")
        for (line, sense, meaning) in [("river","bank.shore","河岸"),("money","bank.finance","银行"),
                                       ("plane","take-off.flight","起飞"),("jacket","take-off.remove","脱下")] {
            let button = app.buttons["line." + line]
            if !button.isHittable { app.swipeUp() }
            button.tap()
            let definition = app.staticTexts["meaning." + sense]
            XCTAssertTrue(definition.waitForExistence(timeout: 6))
            XCTAssertTrue(definition.label.contains(meaning))
            capture(app, "sense-" + line)
            app.buttons["close.sense"].tap()
            XCTAssertTrue(definition.waitForNonExistence(timeout: 5))
        }
        XCTAssertTrue(app.buttons["line.jacket"].exists)
    }
}
