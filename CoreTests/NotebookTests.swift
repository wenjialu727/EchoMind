import XCTest
import EchoCore

final class NotebookTests: XCTestCase {
    private var lexicon: Reading {
        get throws {
            try Reading(data: Data(#"""
            {"title":"A","version":"s1","entries":[
            {"id":"river","term":"bank","part":"n.","meaning":"河岸","clue":"water"},
            {"id":"money","term":"bank","part":"n.","meaning":"银行","clue":"money"},
            {"id":"flight","term":"take off","part":"v.","meaning":"起飞","clue":"flight"}],
            "examples":[{"id":"l","text":"The bank closes.","surface":"bank","occurrence":0,"sense":"money"}]}
            """#.utf8))
        }
    }
    private let date = Date(timeIntervalSince1970: 1_810_000_000)
    private var location: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    func testDifferentDictionaryEditionKeepsVisibleSnapshotAndPendingQuestion() throws {
        let path = location
        defer { try? FileManager.default.removeItem(at: path) }
        var file = try NotebookFile(url:path)
        let old = try lexicon
        let v = try file.update { try $0.save(title:"",body:"A river bank. We rested on the bank.") }
        let first = try v.sentences[0].select(in:v.id,from:2,to:2)
        let second = try v.sentences[1].select(in:v.id,from:4,to:4)
        try file.update { try $0.confirm("river",at:first,using:old) }
        let pending = try file.update { try $0.begin(using:old,on:date) }
        let replacement = try Reading(data:Data(#"""
        {"title":"Edited","version":"s2","entries":[
        {"id":"river","term":"bank","part":"noun","meaning":"河岸边","clue":"new example."}],
        "examples":[{"id":"l","text":"The bank.","surface":"bank","occurrence":0,"sense":"river"}]}
        """#.utf8))
        file = try NotebookFile(url:path)
        XCTAssertEqual(file.book.candidates("bank",using:replacement).first,old.lookup("bank").first)
        try file.update { try $0.confirm("river",at:second,using:replacement) }
        let reopened = try NotebookFile(url:path).book
        XCTAssertEqual(reopened.cards.count,1)
        XCTAssertEqual(reopened.cards.first?.sources,[second,first])
        XCTAssertEqual(reopened.at(first)?.sense,reopened.at(second)?.sense)
        XCTAssertEqual(reopened.study?.pending,pending)
        XCTAssertEqual(reopened.at(second)?.sense.meaning,"河岸")
    }

    func testSnapshotConflictFailsBeforeReplacingReadableBytes() throws {
        let path = location
        defer { try? FileManager.default.removeItem(at: path) }
        var file = try NotebookFile(url:path)
        let d = try lexicon
        let v = try file.update { try $0.save(title:"",body:"The bank. Another bank.") }
        for line in v.sentences {
            let a = try line.select(in:v.id,from:1,to:1)
            try file.update { try $0.confirm("money",at:a,using:d) }
        }
        let before = try Data(contentsOf:path)
        let original = file.book
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with:before) as? [String:Any])
        var marks = try XCTUnwrap(object["marks"] as? [[String:Any]])
        var sense = try XCTUnwrap(marks[1]["sense"] as? [String:Any])
        sense["meaning"] = "金融机构"
        marks[1]["sense"] = sense
        object["marks"] = marks
        let inconsistent = try JSONDecoder().decode(Notebook.self,from:JSONSerialization.data(withJSONObject:object))
        XCTAssertThrowsError(try file.update { $0 = inconsistent }) {
            XCTAssertEqual($0 as? StudyError,.senseConflict)
        }
        XCTAssertEqual(file.book,original)
        XCTAssertEqual(try Data(contentsOf:path),before)
        XCTAssertEqual(try NotebookFile(url:path).book,original)
    }

    func testPersonalCorrectionDoesNotSpendANewQuotaOrLosePause() throws {
        let path = location
        defer { try? FileManager.default.removeItem(at: path) }
        let d = try lexicon
        var file = try NotebookFile(url:path)
        let v = try file.update { try $0.save(title:"",body:"Bank on it. Bank on her.") }
        let a = try v.sentences[0].select(in:v.id,from:0,to:0)
        let b = try v.sentences[1].select(in:v.id,from:0,to:0)
        try file.update {
            try $0.define("指望",at:a,using:d)
            try $0.configure(StudyPlan(mode:.personal),using:d.catalog)
        }
        let lesson = try file.update { try $0.begin(using:d,on:date) }
        let shown = try file.update { try $0.help(lesson,on:date) }
        let result = try file.update { try $0.finish(.rating(.known),lesson:shown,on:date) }
        let id = try XCTUnwrap(result.attempt?.senseID)
        try file.update {
            $0.pause(id,paused:true)
            try $0.confirm("money",at:a,using:d)
        }
        file = try NotebookFile(url:path)
        try file.update { try $0.define("指望",at:b,using:d) }
        XCTAssertEqual(file.book.at(b)?.sense.id,id)
        try file.update { try $0.define(" 指望 ",at:a,using:d) }
        XCTAssertEqual(file.book.at(a)?.sense.id,id)
        XCTAssertEqual(file.book.cards.count,1)
        XCTAssertEqual(file.book.cards.first?.sources.count,2)
        XCTAssertTrue(file.book.study?.paused.contains(id) == true)
        let plan = file.book.agenda(using:d.catalog,on:date)
        XCTAssertEqual(plan.learned,1)
        XCTAssertTrue(plan.fresh.isEmpty)
        try file.update { try $0.define("依赖某人",at:b,using:d) }
        XCTAssertNotEqual(file.book.at(b)?.sense.id,id)
        XCTAssertEqual(try NotebookFile(url:path).book.attempts.count,1)
    }

    func testSentencesAndUnicode() throws {
        let lines = Sentence.split("Mr. Lee paid $3.50 at a U.S. bank. 📘 银行 Bank, bank!\r\nWe can’t wait。快看！")
        XCTAssertEqual(lines.map(\.text), ["Mr. Lee paid $3.50 at a U.S. bank.", "📘 银行 Bank, bank!", "We can’t wait。","快看！"])
        guard lines.count == 4 else { return }
        XCTAssertEqual(lines[2].words.map(\.word), ["We","can’t","wait"])
        let second = try lines[1].select(in: "version", from: 1, to: 1)
        XCTAssertEqual(second.start, "📘 银行 Bank, ".utf16.count)
        XCTAssertEqual(second.selected, "bank")
    }

    func testPhraseLimitsAndReverseDirection() throws {
        let s = try XCTUnwrap(Sentence.split("Planes take  off, usually at noon.").first)
        XCTAssertEqual(try s.select(in:"a", from:2, to:1).selected, "take  off")
        XCTAssertThrowsError(try s.select(in:"a", from:2, to:3))
        XCTAssertThrowsError(try s.select(in:"a", from:0, to:5))
        XCTAssertThrowsError(try s.select(in:"a", from:-1, to:4))
        XCTAssertThrowsError(try s.select(in:"a", from:1, to:8))
        XCTAssertEqual(try Sentence.split("Bank.").first?.select(in:"a",from:0,to:0).selected,"Bank")
    }

    func testBoundariesAndStaleRevision() throws {
        var b = Notebook()
        for text in ["\n  ","+++","仅中文。",String(repeating:"a",count:20_001)] {
            XCTAssertThrowsError(try b.save(title:"",body:text))
        }
        let one = try b.save(title:"",body:"A bank.")
        XCTAssertEqual(one.title,"A bank.")
        XCTAssertThrowsError(try b.save(title:"",body:one.body,editing:one))
        let two = try b.save(title:"Edited",body:"Another sentence.",editing:one)
        XCTAssertThrowsError(try b.save(title:"",body:"stale",editing:one))
        XCTAssertEqual(b.history(one.document), [two,one])
        XCTAssertEqual(b.latest, [two])
        XCTAssertEqual(two.number,2)
    }

    func testTitleStopsAtFirstSentenceOrWholeWord() throws {
        var b = Notebook()
        XCTAssertEqual(try b.save(title:"",body:"We see the river bank. Planes take off now.").title,
                       "We see the river bank.")
        let long = try b.save(title:"",body:"A new library opens near the university campus.")
        XCTAssertEqual(long.title,"A new library opens near the…")
        XCTAssertEqual(try b.save(title:"",body:String(repeating:"x",count:50)).title,"英文材料")
    }

    func testAnswerIntervalFollowsLocalCalendarAndOneAnswerPerDay() throws {
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT:8*3600))
        var b = Notebook()
        let d = try lexicon
        let v = try b.save(title:"",body:"A bank.")
        let a = try v.sentences[0].select(in:v.id,from:1,to:1)
        try b.confirm("river",at:a,using:d)
        var today = try XCTUnwrap(cal.date(from:DateComponents(year:2026,month:12,day:31,hour:23,minute:59)))
        for days in [1,3,7,14,30,30,1] {
            let item = try b.question(for:"river",using:d,on:today,calendar:cal)
            let correct = b.attempts.count < 6
            let result = try b.submit(.choice(correct ? "river" : "money"),for:item,on:today,calendar:cal)
            XCTAssertEqual(result.next,cal.date(byAdding:.day,value:days,to:cal.startOfDay(for:today)))
            XCTAssertTrue(b.due(on:result.next.addingTimeInterval(-1),calendar:cal).isEmpty)
            today = result.next
        }
        XCTAssertEqual(b.attempts.last?.streak,0)
    }

    func testDistinctMeaningsMergeAndReplaceAtExactPosition() throws {
        var b = Notebook()
        let d = try lexicon
        let v = try b.save(title:"",body:"The bank faces the river bank. Another bank opens.")
        let a = try v.sentences[0].select(in:v.id,from:1,to:1)
        let r = try v.sentences[0].select(in:v.id,from:5,to:5)
        let c = try v.sentences[1].select(in:v.id,from:1,to:1)
        for item in [a,a,r,c] { try b.confirm("money",at:item,using:d) }
        XCTAssertEqual(b.marks.count,3)
        XCTAssertEqual(b.cards.count,1)
        try b.confirm("river",at:r,using:d)
        XCTAssertEqual(b.cards.count,2)
        XCTAssertEqual(b.cards.first(where: { $0.id == "money" })?.sources,[c,a])
        XCTAssertEqual(b.at(r)?.sense.meaning,"河岸")
        XCTAssertThrowsError(try b.confirm("flight",at:r,using:d))
        try b.define("银行",at:c,using:d)
        XCTAssertEqual(b.at(c)?.sense.id,"money")
        b.unmark(c)
        XCTAssertEqual(b.marks.count,2)
    }

    func testAtomicSaveRestartAndOldVersion() throws {
        let path = location
        defer { try? FileManager.default.removeItem(at: path) }
        var file = try NotebookFile(url:path)
        let d = try lexicon
        let one = try file.update { try $0.save(title:"Flight",body:"We take off soon.") }
        let a = try one.sentences[0].select(in:one.id,from:1,to:2)
        try file.update { try $0.confirm("flight",at:a,using:d) }
        let two = try file.update { try $0.save(title:"Trip",body:"Our flight was cancelled.",editing:one) }
        let b = try NotebookFile(url:path).book
        XCTAssertEqual(b.latest,[two])
        XCTAssertTrue(b.revision(a.revision)?.resolves(a) == true)
        XCTAssertFalse(two.resolves(a))
        XCTAssertEqual(b.at(a)?.sense.id,"flight")
        let f = try two.sentences[0].select(in:one.id,from:0,to:0)
        XCTAssertThrowsError(try file.update { try $0.define("我们的",at:f,using:d) })
        XCTAssertEqual(try NotebookFile(url:path).book,b)
    }

    func testUnreadableAndUnwritableNeverResetSavedData() throws {
        let path = location
        defer { try? FileManager.default.removeItem(at:path) }
        var file = try NotebookFile(url:path.appendingPathComponent("data"))
        let bad = Data("{not-json}".utf8)
        try bad.write(to:path)
        XCTAssertThrowsError(try NotebookFile(url:path))
        XCTAssertThrowsError(try file.update { try $0.save(title:"",body:"new text") })
        XCTAssertTrue(file.book.latest.isEmpty)
        XCTAssertEqual(try Data(contentsOf:path),bad)
    }

    func testManualDefinitionRecallAndCorrection() throws {
        var b = Notebook()
        let d = try lexicon
        let v = try b.save(title:"",body:"Her career will take off.")
        let a = try v.sentences[0].select(in:v.id,from:3,to:4)
        XCTAssertThrowsError(try b.define(" ",at:a,using:d))
        try b.define(" 迅速发展 ",at:a,using:d)
        let saved = try XCTUnwrap(b.at(a))
        XCTAssertEqual(saved.sense.meaning,"迅速发展")
        let q = try b.question(for:saved.sense.id,using:d,on:date)
        XCTAssertTrue(q.recall)
        XCTAssertThrowsError(try b.submit(.choice("flight"),for:q,on:date))
        let result = try b.submit(.recall(false),for:q,on:date)
        XCTAssertNil(result.choice)
        XCTAssertFalse(result.success)
        XCTAssertTrue(b.due(on:date).isEmpty)
        XCTAssertThrowsError(try b.submit(.recall(true),for:q,on:date))
        try b.confirm("flight",at:a,using:d)
        XCTAssertEqual(b.due(on:date).map(\.id),["flight"])
        XCTAssertThrowsError(try b.submit(.recall(true),for:q,on:result.next))
    }

    func testFirstAnswerDoesNotChangeAfterRestartAndOtherSenseStillDue() throws {
        let path = location
        defer { try? FileManager.default.removeItem(at:path) }
        var store = try NotebookFile(url:path)
        let d = try lexicon
        let v = try store.update { try $0.save(title:"", body:"A bank by the river bank.") }
        try store.update {
            try $0.confirm("money",at:v.sentences[0].select(in:v.id,from:1,to:1),using:d)
            try $0.confirm("river",at:v.sentences[0].select(in:v.id,from:5,to:5),using:d)
        }
        let q = try store.book.question(for:"river",using:d,on:date)
        XCTAssertEqual(Set(q.choices.map(\.id)), ["river","money"])
        XCTAssertThrowsError(try store.update { try $0.submit(.recall(true),for:q,on:date) })
        let result = try store.update { try $0.submit(.choice("money"),for:q,on:date) }
        XCTAssertFalse(result.success)
        var again = try NotebookFile(url:path)
        XCTAssertThrowsError(try again.update { try $0.submit(.choice("river"),for:q,on:date) })
        XCTAssertEqual(again.book.attempts.count,1)
        XCTAssertEqual(again.book.due(on:date).map(\.id),["money"])
        XCTAssertEqual(again.book.due(on:result.next).map(\.id),["river","money"])
        let retry = try again.book.question(for:"river",using:d,on:result.next)
        let pass = try again.update { try $0.submit(.choice("river"),for:retry,on:result.next) }
        XCTAssertEqual(pass.streak,1)
    }
}
