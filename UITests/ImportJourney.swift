import UIKit
import XCTest

final class ImportJourney: XCTestCase {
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
            capture("failure")
            add(XCTAttachment(string:app.debugDescription))
        }
        super.tearDown()
    }

    private func button(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let item = app.buttons[id]
        XCTAssertTrue(item.waitForExistence(timeout:20),id,file:file,line:line)
        if !item.isHittable { app.swipeUp() }
        XCTAssertTrue(item.isEnabled,id,file:file,line:line)
        item.tap()
    }

    private func launch(_ data: Data, format: String) {
        continueAfterFailure = false
        app.launchEnvironment["ECHO_TEST_ID"] = UUID().uuidString
        // Supply a real file to the same import path, without controlling system picker chrome.
        app.launchEnvironment["ECHO_IMPORT_DATA"] = format + ":" + data.base64EncodedString()
        app.launch()
        button("home.new")
        button("import.test")
    }

    func testImportPhoto() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let expected = "The plane will take off at noon."
        let size = CGSize(width:280,height:1560)
        let image = UIGraphicsImageRenderer(size:size,format:format).pngData { renderer in
            UIColor.white.setFill()
            renderer.fill(CGRect(origin:.zero,size:size))
            let ctx = renderer.cgContext
            ctx.translateBy(x:0,y:size.height)
            ctx.rotate(by:-.pi/2)
            (expected as NSString).draw(at:CGPoint(x:58,y:86),withAttributes:[
                .font:UIFont.systemFont(ofSize:84),.foregroundColor:UIColor.black
            ])
        }
        launch(image,format:"png")
        XCTAssertTrue(app.buttons["scan.rotate"].waitForExistence(timeout:20))
        capture("30-original")
        button("scan.rotate")
        let dimensions = app.staticTexts["scan.dimensions"]
        let wide = XCTNSPredicateExpectation(predicate:NSPredicate(format:"label BEGINSWITH '1'"),object:dimensions)
        XCTAssertEqual(XCTWaiter.wait(for:[wide],timeout:8),.completed)
        button("scan.crop")
        let slider = app.sliders.firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout:8))
        if !slider.isHittable { app.swipeUp() }
        slider.adjust(toNormalizedSliderPosition:0.2)
        capture("31-processed")
        button("scan.recognize")
        let editor = app.textViews["editor.text"]
        let recognized = XCTNSPredicateExpectation(predicate:NSPredicate(format:"value CONTAINS[c] 'take off'"),object:editor)
        XCTAssertEqual(XCTWaiter.wait(for:[recognized],timeout:50),.completed)
        print("PROBE IMPORT OCR \(editor.value as? String ?? "")")
        capture("32-ocr")
        button("editor.clear")
        let note = app.staticTexts["editor.saveNote"]
        XCTAssertTrue(note.waitForExistence(timeout:10))
        XCTAssertTrue(note.label.contains("保留整张原图和识别初稿"))
        editor.tap()
        editor.typeText("The plane will take off at six.")
        button("editor.save")
        let version = app.staticTexts["reader.info"]
        XCTAssertTrue(version.waitForExistence(timeout:14))
        XCTAssertTrue(version.label.contains("V2"))
        capture("33-corrected")
        app.terminate()
        app.launch()
        button("home.recent")
        button("reader.versions")
        let old = app.buttons.matching(NSPredicate(format:"identifier == 'reader.open.1' OR label BEGINSWITH 'V1'")).firstMatch
        XCTAssertTrue(old.waitForExistence(timeout:12))
        old.tap()
        XCTAssertTrue(app.staticTexts["original.version"].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS[c] 'noon'")).firstMatch.waitForExistence(timeout:10))
        let originalImage = app.images["original.pixels"]
        XCTAssertTrue(originalImage.waitForExistence(timeout:10))
        capture("34-raw")
        let rotate = app.buttons["original.rotate"]
        for angle in [90,180,270,0] {
            button("original.rotate")
            let done = NSPredicate(format:"value == %@", "\(angle)°")
            XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:done,object:rotate)],timeout:6),.completed)
            if angle == 90 {
                XCTAssertGreaterThan(originalImage.frame.width,originalImage.frame.height)
                capture("34b-upright")
            }
        }
        XCTAssertTrue(app.staticTexts["original.version"].label.contains("V1"))
        print("PROBE ORIENTATION full turn, original version still open")
    }

    private func ask(_ scene: String) {
        button("context.ask")
        let reply = app.staticTexts["context.translation"]
        let failure = app.staticTexts["context.failed"]
        let result = app.staticTexts.matching(NSPredicate(format:"identifier == 'context.translation' OR identifier == 'context.failed' OR identifier == 'context.uncertain'"))
        XCTAssertTrue(result.firstMatch.waitForExistence(timeout:128))
        if reply.exists {
            print("PROBE CONTEXT \(scene) translation=\(reply.label)")
            if scene == "37-context" {
                let proposal = app.buttons["context.apply"]
                XCTAssertTrue(proposal.exists)
                print("PROBE CONTEXT sense suggestion=\(proposal.label)")
            }
        } else if app.staticTexts["context.uncertain"].exists {
            XCTAssertEqual(scene,"37-context")
            XCTAssertFalse(app.buttons["context.apply"].exists)
            XCTAssertTrue(app.buttons["sense.manual"].exists)
            print("PROBE CONTEXT \(scene) uncertain, no automatic suggestion")
        } else {
            XCTAssertTrue(failure.exists)
            XCTAssertFalse(app.buttons["context.apply"].exists)
            if scene == "39-translation" {
                XCTAssertFalse(failure.label.contains("手选"))
                XCTAssertTrue(failure.label.contains("继续阅读"))
            } else {
                XCTAssertTrue(failure.label.contains("手选释义"))
                XCTAssertTrue(app.buttons["sense.manual"].exists)
            }
            print("PROBE CONTEXT \(scene) fallback \(failure.label)")
        }
        capture(scene)
    }

    private func verifyEditor(_ gloss: String) {
        let field = app.descendants(matching:.any)["sense.custom"]
        let save = app.buttons["sense.save"]
        XCTAssertTrue(field.waitForExistence(timeout:8))
        XCTAssertTrue((field.value as? String)?.lowercased().contains(gloss) == true)
        XCTAssertTrue(field.isHittable && save.isHittable && save.isEnabled)
        let editor = field.frame
        let action = save.frame
        XCTAssertGreaterThan(editor.height, 0)
        XCTAssertLessThanOrEqual(editor.maxY,action.minY + 1)
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            XCTAssertLessThanOrEqual(action.maxY,keyboard.frame.minY + 1)
        }
        print("PROBE EDITOR field=\(editor) save=\(action) keyboard=\(keyboard.exists)")
    }

    func testRecoverPersonalEdit() {
        launch(Data("We sat on the river bank.".utf8),format:"txt")
        XCTAssertTrue(app.descendants(matching:.any)["import.ready"].waitForExistence(timeout:15))
        button("editor.save")
        button("token.0.5")
        button("sense.manual")
        let field = app.descendants(matching:.any)["sense.custom"]
        XCTAssertTrue(field.waitForExistence(timeout:8))
        field.tap()
        field.typeText("my draft")
        let hide = app.buttons["收起键盘"]
        if hide.exists && hide.isHittable { hide.tap() }
        button("sense.bank.shore")
        button("sense.cancel")
        let keep = app.buttons.matching(NSPredicate(format:"identifier == 'sense.keep' OR label == '继续编辑'")).firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout:10))
        keep.tap()
        verifyEditor("my draft")
        capture("59-recovered")
        button("sense.save")
        let saved = NSPredicate(format:"exists == true AND label CONTAINS[c] 'my draft'")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:saved,object:app.staticTexts["reader.notice"])],timeout:10),.completed)
    }

    func testTwoPersonalMeanings() {
        let input = "Her interest in physics grew. The loan earns interest monthly."
        launch(Data(input.utf8),format:"txt")
        XCTAssertTrue(app.descendants(matching:.any)["import.ready"].waitForExistence(timeout:15))
        button("editor.save")
        for (id, gloss) in [("token.0.1","curiosity"),("token.1.3","cost of borrowing")] {
            button(id)
            button("sense.manual")
            let field = app.descendants(matching:.any)["sense.custom"]
            XCTAssertTrue(field.waitForExistence(timeout:8))
            if !field.isHittable { app.swipeUp() }
            field.tap()
            field.typeText(gloss)
            verifyEditor(gloss)
            capture(id == "token.0.1" ? "56-personal-edit" : "57-personal-second")
            button("sense.save")
            let notice = app.staticTexts["reader.notice"]
            let saved = NSPredicate(format:"exists == true AND label CONTAINS[c] %@",gloss)
            XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:saved,object:notice)],timeout:10),.completed)
        }
        let tab = app.tabBars.buttons["生词本"]
        XCTAssertTrue(tab.waitForExistence(timeout:10))
        tab.tap()
        let count = app.staticTexts["book.count"]
        XCTAssertTrue(count.waitForExistence(timeout:10))
        XCTAssertTrue(count.label.contains("2 个词义"))
        capture("58-personal-pair")
    }

    func testImportText() {
        let input = "A heron stood on the muddy river bank. A paper lantern glowed."
        launch(Data([0xef,0xbb,0xbf]) + Data(input.utf8),format:"txt")
        let ready = app.descendants(matching:.any)["import.ready"]
        XCTAssertTrue(ready.waitForExistence(timeout:14))
        XCTAssertEqual(app.textViews["editor.text"].value as? String,input)
        capture("35-txt")
        button("editor.save")
        button("token.1.2")
        XCTAssertTrue(app.buttons["sense.dict.1.lantern.lantern.0"].waitForExistence(timeout:10))
        capture("36-lexicon")
        button("sense.cancel")
        button("token.0.7")
        ask("37-context")
        XCTAssertFalse(app.buttons["sense.save"].isEnabled)
        if app.buttons["context.apply"].exists {
            button("context.apply")
            let field = app.descendants(matching:.any)["sense.custom"]
            let chosen = app.staticTexts["sense.preview"]
            XCTAssertTrue(chosen.exists || field.exists)
            XCTAssertTrue(app.buttons["sense.save"].isEnabled)
            capture("37b-accepted")
            print("PROBE OFFER user applied a suggestion, approval still required")
            button("sense.cancel")
            button("token.0.7")
        }
        button("sense.bank.shore")
        let preview = app.staticTexts["sense.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout:5))
        XCTAssertTrue(preview.label.contains("河岸"))
        button("sense.save")
        XCTAssertTrue(app.staticTexts["reader.notice"].waitForExistence(timeout:15))
        XCTAssertTrue(app.staticTexts["reader.notice"].label.contains("河岸"))
        capture("38-confirm")
        button("translate.0")
        ask("39-translation")
        button("translation.done")
    }
}
