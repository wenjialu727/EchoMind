import XCTest
import EchoCore

final class ExposureTests: XCTestCase {
    private let now = Date(timeIntervalSince1970:1_810_000_000)
    private var cal: Calendar {
        var value = Calendar(identifier:.gregorian)
        value.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        return value
    }

    private func fixture(two: Bool = false) throws -> (Reading,Notebook) {
        let d = try Reading(data:Data(#"""
        {"title":"Read","version":"1","entries":[
          {"id":"river","term":"bank","part":"n.","meaning":"河岸","clue":""},
          {"id":"money","term":"bank","part":"n.","meaning":"银行","clue":""}
        ],"examples":[{"id":"1","text":"A steep bank.","surface":"bank","occurrence":0,"sense":"river"}]}
        """#.utf8))
        var b = Notebook()
        let v = try b.save(title:"",body:"A steep bank. A local bank.")
        try b.confirm("river",at:v.sentences[0].select(in:v.id,from:2,to:2),using:d)
        if two { try b.confirm("money",at:v.sentences[1].select(in:v.id,from:2,to:2),using:d) }
        return (d,b)
    }

    func testLeavingSpellingPromptBeforeAnswerSurvivesDiskRestart() throws {
        let (d,base) = try fixture()
        for pending in [false,true] {
            let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at:path) }
            var file = try NotebookFile(url:path)
            try file.update { $0 = base }
            let before = pending ? try file.update { try $0.begin(using:d,on:now,calendar:cal) } : nil
            let item = try XCTUnwrap(file.book.practiceBatch(.spelling,using:d,on:now,calendar:cal).items.first)
            let drill = try file.update { $0.practice(item,kind:.spelling,using:d,on:now,calendar:cal) }
            XCTAssertEqual(drill.spellingMeaning,"河岸")
            var restored = try NotebookFile(url:path)
            XCTAssertTrue(restored.book.attempts.isEmpty)
            XCTAssertEqual(restored.book.agenda(using:d.catalog,on:now,calendar:cal).practiced,0)
            let q = try restored.update { try $0.begin(using:d,on:now,calendar:cal) }
            if let before {
                XCTAssertEqual(q.id,before.id)
                XCTAssertEqual(q.options,before.options)
            }
            XCTAssertTrue(q.answerSeen && !q.hinted)
            let result = try restored.update { try $0.finish(.choice("river"),lesson:q,on:now,calendar:cal) }
            let row = try XCTUnwrap(result.attempt)
            XCTAssertTrue(row.success && row.weak && !row.independent)
            XCTAssertEqual(row.streak,0)
            XCTAssertEqual(row.detail?.answerSeen,true)
        }
    }

    func testOnlyTheDisplayedMeaningCountsEvenIfGradingOriginalPendingObject() throws {
        let (d,base) = try fixture(two:true)
        var b = base
        let first = try b.begin(using:d,on:now,calendar:cal)
        let batch = b.practiceBatch(.spelling,using:d,on:now,calendar:cal)
        XCTAssertEqual(batch.total,2)
        let target = try XCTUnwrap(batch.items.first { $0.id == first.item.id })
        _ = b.practice(target,kind:.spelling,using:d,on:now,calendar:cal)
        let answer = try b.finish(.choice(target.id),lesson:first,on:now,calendar:cal)
        XCTAssertEqual(answer.attempt?.independent,false)
        let second = try b.begin(using:d,on:now,calendar:cal)
        XCTAssertNotEqual(second.item.id,target.id)
        XCTAssertFalse(second.answerSeen)
        XCTAssertTrue(try b.finish(.choice(second.item.id),lesson:second,on:now,calendar:cal).attempt?.independent == true)
    }

    func testSameDirectionHintFeedbackAndNextDay() throws {
        let (d,base) = try fixture()
        var due = base
        let first = try due.begin(using:d,on:now,calendar:cal)
        let initial = try XCTUnwrap(due.finish(.choice("river"),lesson:first,on:now,calendar:cal).attempt)
        let day = initial.next
        let tomorrow = try XCTUnwrap(cal.date(byAdding:.day,value:1,to:day))
        let later = try XCTUnwrap(cal.date(byAdding:.day,value:3,to:day))
        try due.configure(StudyPlan(mode:.personal,spelling:true),using:d.catalog)
        let item = try XCTUnwrap(due.practiceItems(.spelling,using:d,on:day,calendar:cal).first)
        let spell = due.practice(item,kind:.spelling,using:d,on:day,calendar:cal)
        for mode in ["prompt","hint","pass","miss","giveUp"] {
            var b = due
            switch mode {
            case "hint": _ = try b.help(spell,on:day,calendar:cal)
            case "pass": try b.finish(.spelling("bank"),lesson:spell,on:day,calendar:cal)
            case "miss": try b.finish(.spelling("ban"),lesson:spell,on:day,calendar:cal)
            case "giveUp": try b.finish(.giveUp,lesson:spell,on:day,calendar:cal)
            default: break
            }
            XCTAssertEqual(b.attempts,[initial])
            let q = try b.begin(using:d,on:day,calendar:cal)
            XCTAssertEqual(q.hinted,mode == "hint")
            XCTAssertEqual(q.answerSeen,!["prompt","hint"].contains(mode))
            var afterMidnight = b
            let fresh = try afterMidnight.begin(using:d,on:tomorrow,calendar:cal)
            XCTAssertFalse(fresh.answerSeen || fresh.hinted)
            let row = try XCTUnwrap(b.finish(.spelling("bank"),lesson:q,on:day,calendar:cal).attempt)
            XCTAssertEqual(row.independent,mode == "prompt")
            XCTAssertEqual(row.streak,mode == "prompt" ? 2 : 0)
            XCTAssertEqual(row.next,mode == "prompt" ? later : tomorrow)
        }
    }

    func testWeakPromptShowsEnglishButDoesNotRevealItsMeaningUntilFeedback() throws {
        let (d,base) = try fixture()
        var b = base
        let first = try b.begin(using:d,on:now,calendar:cal)
        let row = try XCTUnwrap(b.finish(.giveUp,lesson:first,on:now,calendar:cal).attempt)
        let day = row.next
        let card = try XCTUnwrap(b.practiceItems(.weak,using:d,on:day,calendar:cal).first)
        let drill = b.practice(card,kind:.weak,using:d,on:day,calendar:cal)
        XCTAssertEqual(drill.format,.choice)
        var spelling = b
        try spelling.configure(StudyPlan(mode:.personal,spelling:true),using:d.catalog)
        XCTAssertTrue(try spelling.begin(using:d,on:day,calendar:cal).answerSeen)
        XCTAssertFalse(try b.begin(using:d,on:day,calendar:cal).answerSeen)
        try b.finish(.giveUp,lesson:drill,on:day,calendar:cal)
        // Old saves have exercise feedback but no record of the drill prompt.
        var archive = try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(b)) as? [String:Any])
        var state = try XCTUnwrap(archive["study"] as? [String:Any])
        state.removeValue(forKey:"termShownAt")
        archive["study"] = state
        var legacy = try JSONDecoder().decode(Notebook.self,from:JSONSerialization.data(withJSONObject:archive))
        XCTAssertTrue(try legacy.begin(using:d,on:day,calendar:cal).answerSeen)
        XCTAssertEqual(legacy.attempts,[row])
    }
}
