import XCTest
import EchoCore

final class SpellingGuideTests: XCTestCase {
    func testOnlyAmbiguousBookPromptsHaveAClue() throws {
        let data = Data(#"""
        {"title":"Spelling","version":"1","entries":[
          {"id":"a","term":"finally","part":"adv.","meaning":"终于","clue":""},
          {"id":"b","term":"eventually","part":"adv.","meaning":"终于","clue":""},
          {"id":"c","term":"license","part":"n.","meaning":"执照","clue":""},
          {"id":"d","term":"licence","part":"n.","meaning":"执照","clue":""},
          {"id":"e","term":"permit","part":"v.","meaning":"执照","clue":""}
        ],"examples":[{"id":"1","text":"We finally agreed.","surface":"finally","occurrence":0,"sense":"a"}]}
        """#.utf8)
        let exam = Data(#"{"basic":["finally","license","permit"],"extensionWords":["eventually","licence"]}"#.utf8)
        let reading = try Reading(data:data,exam:exam)
        let guides = reading.catalog.entries(.combined).map { reading.catalog.targetDescription(for:$0) }
        XCTAssertTrue(guides[0]?.contains("7 个") == true)
        XCTAssertTrue(guides[1]?.contains("10 个") == true)
        XCTAssertTrue(guides[2]?.contains("美式") == true)
        XCTAssertTrue(guides[3]?.contains("英式") == true)
        XCTAssertNil(guides[4])
        var book = Notebook()
        try book.collectExample("1",in:reading)
        let now = Date()
        let item = try XCTUnwrap(book.practiceItems(.spelling,using:reading,on:now).first)
        let q = book.practice(item,kind:.spelling,using:reading,on:now)
        XCTAssertNotNil(q.spellingPrompt)
        XCTAssertNil(q.spellingGuide(in:reading))
        XCTAssertFalse(try book.finish(.spelling("eventually"),lesson:q,on:now).success)
    }
}
