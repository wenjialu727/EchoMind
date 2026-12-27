import XCTest
import UIKit

final class MediaJourney: XCTestCase {
    private let app = XCUIApplication()
    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout:22),id,file:file,line:line)
        if !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isEnabled,id,file:file,line:line)
        button.tap()
    }
    private func check(_ id: String, _ text: String, timeout: TimeInterval = 18,
                       file: StaticString = #filePath,line: UInt = #line) {
        let element = app.staticTexts[id]
        let test = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND label CONTAINS %@",text),object:element)
        XCTAssertEqual(XCTWaiter.wait(for:[test],timeout:timeout),.completed,"\(id) expected \(text)",file:file,line:line)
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
            capture("media-failure")
            add(XCTAttachment(string:app.debugDescription))
        }
        super.tearDown()
    }
    private func launch(_ sample: String) {
        continueAfterFailure = false
        app.launchEnvironment["ECHO_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["ECHO_IMPORT_DATA"] = sample
        app.launch()
        tap("home.new")
        tap("import.test")
    }

    func testListenAndReturn() throws {
        continueAfterFailure = false
        app.launchEnvironment["ECHO_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["ECHO_IMPORT_DATA"] = "aud:"
        app.launch()
        tap("home.new")
        if app.staticTexts["import.missingAudio"].waitForExistence(timeout:2) {
            throw XCTSkip("Missing synthetic fixture. Use bash Tools/ios.sh offline.")
        }
        tap("import.test")
        XCTAssertTrue(app.buttons["audio.transcribe"].waitForExistence(timeout:20))
        capture("60-listen")
        tap("audio.play")
        let clock = app.staticTexts["audio.clock"]
        let advanced = XCTNSPredicateExpectation(predicate:NSPredicate(format:"NOT (label BEGINSWITH '0:00')"),object:clock)
        XCTAssertEqual(XCTWaiter.wait(for:[advanced],timeout:10),.completed)
        tap("audio.play")
        capture("61-paused")
        tap("audio.transcribe")
        let ready = app.staticTexts["audio.ready"]
        let alert = app.alerts.firstMatch
        let result = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in
            ready.exists || alert.exists
        },object:app)
        XCTAssertEqual(XCTWaiter.wait(for:[result],timeout:165),.completed)
        if alert.exists {
            XCTFail(alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator:" "))
            return
        }
        XCTAssertTrue(ready.label.contains("校对"))
        let text = app.textViews["editor.text"]
        let transcript = try XCTUnwrap(text.value as? String)
        print("PROBE WHISPER " + transcript)
        XCTAssertTrue(transcript.lowercased().contains("bank"))
        XCTAssertTrue(transcript.lowercased().contains("plane") || transcript.lowercased().contains("take off"))
        capture("62-whisper")
        // The learner keeps a shorter excerpt. No reference text is supplied to the model.
        tap("editor.clear")
        check("editor.saveNote","保留完整原声和转写初稿")
        text.tap()
        text.typeText("We walked along the river bank before breakfast.")
        tap("editor.save")
        check("reader.info","V2")
        tap("audio.range")
        tap("audio.a")
        let slider = app.sliders["audio.slider"]
        XCTAssertTrue(slider.waitForExistence(timeout:15))
        slider.adjust(toNormalizedSliderPosition:0.35)
        tap("audio.b")
        check("audio.loop","片段")
        let selectedRange = app.staticTexts["audio.loop"].label
        capture("63-segment")
        tap("audio.remember")
        check("audio.status","已记住")
        check("audio.status","所有版本和收藏共用")
        tap("token.0.5")
        tap("sense.bank.shore")
        tap("sense.save")
        check("reader.notice","河岸")
        capture("64-audio-mark")
        app.terminate()
        app.launch()
        let review = app.tabBars.buttons["复习"]
        XCTAssertTrue(review.waitForExistence(timeout:24))
        review.tap()
        tap("review.start")
        check("audio.loop",selectedRange)
        check("audio.loop","材料共用片段")
        capture("65-hear-again")
        tap("choice.bank.shore")
        check("quiz.meaning","河岸")
        tap("quiz.origin")
        check("original.version","V2")
        check("originAudio.loop",selectedRange)
        check("originAudio.loop","材料共用片段")
        tap("originAudio.play")
        let sourceClock = app.staticTexts["originAudio.clock"]
        let playing = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND NOT (label BEGINSWITH '0:00')"),object:sourceClock)
        XCTAssertEqual(XCTWaiter.wait(for:[playing],timeout:12),.completed)
        capture("66-source")
        tap("originAudio.play")
        tap("originAudio.all")
        XCTAssertFalse(app.staticTexts["originAudio.loop"].exists)
        tap("originAudio.restore")
        check("originAudio.loop",selectedRange)
        print("PROBE LOOP switched to full track and restored the saved excerpt in place")
        print("PROBE MEDIA decoded audio, local recognition, correction, A-B selection, relaunch, review and source playback")
    }

    private func pdf(_ strings: [String]) -> String {
        let doc = UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:580,height:370))
        let bytes = doc.pdfData { renderer in
            for string in strings {
                renderer.beginPage()
                (string as NSString).draw(at:CGPoint(x:35,y:50),withAttributes:[.font:UIFont.systemFont(ofSize:19)])
            }
        }
        return "pdf:" + bytes.base64EncodedString()
    }

    func testLecturePages() throws {
        launch(pdf(["A lecture on river banks.","The river moves slowly."]))
        check("pdf.count","2")
        tap("pdf.cancel")
        tap("import.test")
        check("pdf.count","2")
        capture("67-pages")
        tap("pdf.extract")
        XCTAssertTrue(app.descendants(matching:.any)["import.ready"].waitForExistence(timeout:20))
        let text = try XCTUnwrap(app.textViews["editor.text"].value as? String)
        let first = try XCTUnwrap(text.range(of:"lecture"))
        let second = try XCTUnwrap(text.range(of:"slowly"))
        XCTAssertLessThan(first.lowerBound,second.lowerBound)
        capture("68-lecture")
        tap("editor.save")
        check("pdf.source","PDF")
        check("reader.info","V1")
        capture("69-pdf-read")
        print("PROBE PDF cancelled once, imported both pages in order via PDFKit")
    }

    func testBlankPDFPreservesEditor() throws {
        launch(pdf(["A page of text.",""]))
        tap("pdf.extract")
        check("pdf.problem","扫描页")
        capture("70-scan-warning")
        tap("pdf.cancel")
        XCTAssertTrue(app.buttons["import.test"].waitForExistence(timeout:12))
        XCTAssertFalse(app.buttons["editor.save"].isEnabled)
    }

    func testInvalidAudioAndSilence() throws {
        launch("wav:" + Data("not a recording".utf8).base64EncodedString())
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout:15))
        app.alerts.firstMatch.buttons.firstMatch.tap()
        XCTAssertFalse(app.buttons["editor.save"].isEnabled)
        app.terminate()
        // One and a half seconds of silence in an 8 kHz, 16-bit, mono WAV.
        var data = Data("RIFF".utf8)
        func append32(_ value: UInt32) { withUnsafeBytes(of:value.littleEndian) { data.append(contentsOf:$0) } }
        append32(24036)
        data.append(Data("WAVEfmt ".utf8))
        append32(16); append32(65537); append32(8000); append32(16000); append32(1048578)
        data.append(Data("data".utf8))
        append32(24000)
        data.append(Data(repeating:0,count:24000))
        launch("wav:" + data.base64EncodedString())
        tap("audio.transcribe")
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout:30))
        XCTAssertTrue(app.alerts.firstMatch.staticTexts.allElementsBoundByIndex.contains { $0.label.contains("清晰声音") })
        capture("71-silence")
        app.alerts.firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["audio.transcribe"].waitForExistence(timeout:15))
        XCTAssertFalse(app.buttons["editor.save"].isEnabled)
        print("PROBE INVALID malformed audio and silence rejected without made-up words")
    }
}
