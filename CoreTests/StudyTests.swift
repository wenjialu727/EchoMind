import XCTest
import EchoCore

final class StudyTests: XCTestCase {
    private let date = Date(timeIntervalSince1970:1_810_000_000)
    private var calendar: Calendar {
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        return cal
    }
    private func day(_ amount: Int) -> Date {
        calendar.date(byAdding:.day,value:amount,to:date)!
    }
    private func small() throws -> Reading {
        let data = Data(#"""
        {"title":"Example","version":"x","entries":[
          {"id":"address.place","term":"address","part":"n.","meaning":"地址","clue":"Write your address here."},
          {"id":"address.solve","term":"address","part":"v.","meaning":"处理","clue":"We address the problem."},
          {"id":"paper","term":"paper","part":"n.","meaning":"纸","clue":""},
          {"id":"file","term":"file","part":"n.","meaning":"文件","clue":""},
          {"id":"incentive","term":"incentive","part":"n.","meaning":"激励","clue":""},
          {"id":"take-off","term":"take off","part":"v.","meaning":"起飞","clue":""}
        ],"examples":[{"id":"1","text":"Write your address here.","surface":"address","occurrence":0,"sense":"address.place"}]}
        """#.utf8)
        return try Reading(data:data,exam:Data(#"{"basic":["address","paper","file"],"extensionWords":["incentive"]}"#.utf8))
    }

    private func sample(_ dictionary: Reading) throws -> Notebook {
        var book = Notebook()
        let v = try book.save(title:"Read",body:"My address changed. We address it. The planes take off.")
        for (i,key) in ["address.place","address.solve","take-off"].enumerated() {
            let source = try v.sentences[i].select(in:v.id,from:i == 2 ? 2 : 1,to:i == 2 ? 3 : 1)
            try book.confirm(key,at:source,using:dictionary)
        }
        return book
    }

    private func rate(_ b: inout Notebook, _ d: Reading, _ value: Rating, when: Date? = nil) throws -> Attempt {
        let now = when ?? date
        let q = try b.begin(using:d,on:now,calendar:calendar)
        let flipped = try b.help(q,on:now,calendar:calendar)
        return try XCTUnwrap(b.finish(.rating(value),lesson:flipped,on:now,calendar:calendar).attempt)
    }

    func testShippedBooksAreUniqueAndResolvable() throws {
        func data(_ name: String) throws -> URL {
            #if os(iOS)
            return try XCTUnwrap(Bundle.main.url(forResource:name,withExtension:name == "English" ? "elex" : "json"))
            #else
            return URL(fileURLWithPath:"Resources/\(name)." + (name == "English" ? "elex" : "json"))
            #endif
        }
        let dictionary = try Reading(data:Data(contentsOf:data("Starter")),supplement:Data(contentsOf:data("Learning")),
                                     lexicon:Lexicon(url:data("English")),exam:Data(contentsOf:data("Exam")))
        let c = dictionary.catalog
        XCTAssertEqual(c.count(.basic),3775)
        XCTAssertEqual(c.count(.advanced),1912)
        XCTAssertEqual(Set(c.entries(.combined).map(\.term)).count,5687)
        XCTAssertEqual(c.entries(.basic).first?.id,"address.place")
        XCTAssertEqual(c.entries(.advanced).first?.term,"hypothesis")
        XCTAssertTrue(c.entries(.combined).allSatisfy { !$0.meaning.isEmpty })
        XCTAssertTrue(Set(c.entries(.basic).map(\.id)).isDisjoint(with:Set(c.entries(.advanced).map(\.id))))
    }

    func testMixedReserveSeparatesMeaningsAndSharesOneCard() throws {
        let d = try small()
        var b = try sample(d)
        try b.configure(StudyPlan(limit:4,preferred:1),using:d.catalog)
        let q = b.agenda(using:d.catalog,on:date,calendar:calendar)
        XCTAssertEqual(q.fresh.map(\.id),["take-off","address.place","paper","file"])
        XCTAssertTrue(q.fresh[1].inBook && q.fresh[1].source != nil)
        XCTAssertEqual(q.due.count,0)
        XCTAssertEqual(try rate(&b,d,.known).senseID,"take-off")
        XCTAssertEqual(try rate(&b,d,.unsure).senseID,"address.place")
        let next = b.agenda(using:d.catalog,on:date,calendar:calendar)
        XCTAssertEqual(next.covered,1)
        XCTAssertEqual(next.learned,2)
        XCTAssertEqual(next.fresh.count,2)
        let tomorrow = b.agenda(using:d.catalog,on:day(1),calendar:calendar)
        XCTAssertEqual(tomorrow.due.map(\.id),["address.place","take-off"])
        XCTAssertTrue(tomorrow.fresh.contains { $0.id == "address.solve" })
        XCTAssertFalse(tomorrow.fresh.contains { $0.id == "address.place" })
    }

    func testPlanSwitchAndDailyLimitAcrossBooks() throws {
        let d = try small()
        var b = Notebook()
        try b.configure(StudyPlan(mode:.exam,limit:1,preferred:0),using:d.catalog)
        let first = try rate(&b,d,.known)
        XCTAssertNil(first.source)
        try b.configure(StudyPlan(mode:.exam,book:.advanced,limit:1,preferred:0),using:d.catalog)
        XCTAssertTrue(b.agenda(using:d.catalog,on:date,calendar:calendar).queue.isEmpty)
        XCTAssertEqual(b.agenda(using:d.catalog,on:day(1),calendar:calendar).queue.first?.id,"incentive")
        try b.configure(StudyPlan(mode:.mixed,book:.combined,limit:1,preferred:0),using:d.catalog)
        let later = b.agenda(using:d.catalog,on:day(6),calendar:calendar)
        XCTAssertEqual(later.due.map(\.id),["address.place"])
        XCTAssertEqual(later.fresh.map(\.id),["incentive"])
        XCTAssertEqual(later.covered,1)
        XCTAssertThrowsError(try b.configure(StudyPlan(limit:2,preferred:4),using:d.catalog))
        XCTAssertEqual(b.plan?.book,.combined)
    }

    func testPendingAndHintSurviveRestartAndCannotBeSubmittedTwice() throws {
        let d = try small()
        let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:location) }
        var file = try NotebookFile(url:location)
        let q = try file.update { book in
            book = try sample(d)
            try book.configure(StudyPlan(mode:.personal,limit:2,preferred:1),using:d.catalog)
            return try book.begin(using:d,on:date,calendar:calendar)
        }
        XCTAssertThrowsError(try file.update { try $0.finish(.rating(.known),lesson:q,on:date,calendar:calendar) })
        let open = try file.update { try $0.help(q,on:date,calendar:calendar) }
        var again = try NotebookFile(url:location)
        XCTAssertEqual(try again.update { try $0.begin(using:d,on:date,calendar:calendar) },open)
        try again.update { try $0.finish(.rating(.known),lesson:open,on:date,calendar:calendar) }
        XCTAssertThrowsError(try again.update { try $0.finish(.rating(.known),lesson:open,on:date,calendar:calendar) })
        _ = try again.update { try rate(&$0,d,.unknown) }
        let follow = try again.update { try $0.begin(using:d,on:day(1),calendar:calendar) }
        XCTAssertEqual(follow.format,.choice)
        let hinted = try again.update { try $0.help(follow,on:day(1),calendar:calendar) }
        var resumed = try NotebookFile(url:location)
        let identical = try resumed.update { try $0.begin(using:d,on:day(1),calendar:calendar) }
        XCTAssertEqual(identical,hinted)
        let answer = try resumed.update { try $0.finish(.choice(identical.item.id),lesson:identical,on:day(1),calendar:calendar) }
        let row = try XCTUnwrap(answer.attempt)
        XCTAssertFalse(row.independent)
        XCTAssertEqual(row.streak,0)
        XCTAssertEqual(row.next,calendar.startOfDay(for:day(2)))
        XCTAssertTrue(row.weak)
        XCTAssertEqual(try NotebookFile(url:location).book.attempts.count,3)
    }

    func testPracticeCorrectionPreservesFirstResult() throws {
        let d = try small()
        var b = try sample(d)
        try b.configure(StudyPlan(mode:.personal,limit:3,preferred:0),using:d.catalog)
        let first = try rate(&b,d,.unknown)
        let item = try XCTUnwrap(b.practiceItems(.weak,using:d,on:date,calendar:calendar).first)
        let exercise = b.practice(item,kind:.spelling,using:d,on:date)
        XCTAssertTrue(try b.finish(.spelling(" TAKE  OFF "),lesson:exercise,on:date,calendar:calendar).success)
        XCTAssertThrowsError(try b.finish(.spelling("take off"),lesson:exercise,on:date,calendar:calendar))
        XCTAssertEqual(b.attempts,[first])
        let snapshot = b.agenda(using:d.catalog,on:date,calendar:calendar)
        XCTAssertEqual(snapshot.corrected,1)
        XCTAssertEqual(snapshot.practiced,1)
        XCTAssertEqual(snapshot.fresh.count,2)
        XCTAssertEqual(snapshot.weak.count,1)
    }

    func testChangedDateRemovedMarkAndPausedSense() throws {
        let d = try small()
        var b = try sample(d)
        try b.configure(StudyPlan(),using:d.catalog)
        let q = try b.begin(using:d,on:date,calendar:calendar)
        XCTAssertThrowsError(try b.help(q,on:day(1),calendar:calendar))
        let flipped = try b.help(q,on:date,calendar:calendar)
        b.unmark(try XCTUnwrap(q.item.source))
        XCTAssertThrowsError(try b.finish(.rating(.known),lesson:flipped,on:date,calendar:calendar))
        let next = try b.begin(using:d,on:date,calendar:calendar)
        b.pause(next.item.id,paused:true)
        XCTAssertNil(b.study?.pending)
        XCTAssertFalse(b.agenda(using:d.catalog,on:date,calendar:calendar).queue.contains { $0.id == next.item.id })
        b.pause(next.item.id,paused:false)
        XCTAssertEqual(b.agenda(using:d.catalog,on:date,calendar:calendar).queue.first?.id,next.item.id)
    }

    func testSourceRotationAndReviewOnly() throws {
        let d = try small()
        var b = Notebook()
        let v = try b.save(title:"",body:"My address changed. What is your address?")
        for (i,j) in [(0,1),(1,3)] {
            try b.confirm("address.place",at:v.sentences[i].select(in:v.id,from:j,to:j),using:d)
        }
        try b.configure(StudyPlan(),using:d.catalog)
        let first = try rate(&b,d,.known)
        try b.configure(StudyPlan(limit:0,preferred:0,pace:.intensive),using:d.catalog)
        let later = b.agenda(using:d.catalog,on:day(3),calendar:calendar)
        XCTAssertEqual(later.due.count,1)
        XCTAssertNotEqual(later.due.first?.source,first.source)
        XCTAssertTrue(later.fresh.isEmpty)
        let q = try b.begin(using:d,on:day(3),calendar:calendar)
        let result = try b.finish(.choice("address.place"),lesson:q,on:day(3),calendar:calendar)
        XCTAssertEqual(result.attempt?.next,calendar.startOfDay(for:day(5)))
        XCTAssertTrue(result.attempt?.independent == true)
    }

    func testHintIsNotErasedByPlanChangesOrPause() throws {
        let d = try small()
        var b = try sample(d)
        b.pause("take-off",paused:true)
        let first = try b.begin(using:d,on:date,calendar:calendar)
        XCTAssertEqual(first.format,.choice)
        _ = try b.help(first,on:date,calendar:calendar)
        b.pause(first.item.id,paused:true)
        b.pause(first.item.id,paused:false)
        try b.configure(StudyPlan(mode:.personal,spelling:true),using:d.catalog)
        try b.configure(nil,using:d.catalog)
        let next = try b.begin(using:d,on:date,calendar:calendar)
        XCTAssertTrue(next.hinted)
        let answer = try b.finish(.choice(next.item.id),lesson:next,on:date,calendar:calendar)
        XCTAssertEqual(answer.attempt?.title,"提示后答对")
        XCTAssertFalse(try b.begin(using:d,on:day(1),calendar:calendar).hinted)
    }

    func testUnknownBeforeUnsureAndPracticeRequiresAnActiveItem() throws {
        let d = try small()
        var b = Notebook()
        try b.configure(StudyPlan(mode:.exam,limit:2,preferred:0),using:d.catalog)
        XCTAssertFalse(b.agenda(using:d.catalog,on:date,calendar:calendar).canSpell)
        let unsure = try rate(&b,d,.unsure)
        let missed = try rate(&b,d,.unknown)
        let agenda = b.agenda(using:d.catalog,on:day(1),calendar:calendar)
        XCTAssertEqual(agenda.due.map(\.id),[missed.senseID,unsure.senseID])
        XCTAssertTrue(agenda.canSpell)
        XCTAssertFalse(agenda.canRecap)
        try b.configure(StudyPlan(mode:.exam,book:.advanced),using:d.catalog)
        let changed = b.agenda(using:d.catalog,on:date,calendar:calendar)
        XCTAssertFalse(changed.canRecap)
        XCTAssertFalse(changed.canSpell)
        XCTAssertEqual(changed.today.count,2)
    }

    func testSpellingHidesEveryMatchingWordWithoutChangingOriginal() throws {
        let d = try small()
        var b = Notebook()
        let original = "📮 Address the address on the addressable envelope."
        let v = try b.save(title:"Text",body:original)
        let source = try v.sentences[0].select(in:v.id,from:2,to:2)
        try b.confirm("address.place",at:source,using:d)
        let card = try XCTUnwrap(b.practiceItems(.spelling,using:d,on:date).first)
        let q = b.practice(card,kind:.spelling,using:d,on:date)
        XCTAssertEqual(q.spellingPrompt,"📮 ______ the ______ on the addressable envelope.")
        XCTAssertEqual(q.item.source?.snapshot,original)
        XCTAssertTrue(v.resolves(source))
        XCTAssertTrue(try b.finish(.spelling("  ADDRESS  "),lesson:q,on:date).success)
        XCTAssertTrue(b.attempts.isEmpty)
        XCTAssertNil(try b.begin(using:d,on:date).spellingPrompt)
    }

    func testSpellingMasksPhrasesAndApostrophes() throws {
        let dictionary = try small()
        for (text,lo,hi,expected) in [
            ("We take  off when they TAKE OFF.",1,2,"We ______ when they ______."),
            ("Don't say don’t again.",2,2,"______ say ______ again.")
        ] {
            var b = Notebook()
            let v = try b.save(title:"",body:text)
            let span = try v.sentences[0].select(in:v.id,from:lo,to:hi)
            try b.define("自定含义",at:span,using:dictionary)
            let item = try XCTUnwrap(b.practiceItems(.spelling,using:dictionary,on:date).first)
            XCTAssertEqual(b.practice(item,kind:.spelling,using:dictionary,on:date).spellingPrompt,expected)
        }
    }

    func testUnfinishedReviewAfterChangingTheSavedMeaning() throws {
        var b = Notebook()
        let d = try small()
        let v = try b.save(title:"Memo",body:"We address the issue.")
        let source = try v.sentences[0].select(in:v.id,from:1,to:1)
        try b.confirm("address.place",at:source,using:d)
        let old = try b.begin(using:d,on:date)
        try b.confirm("address.solve",at:source,using:d)
        XCTAssertThrowsError(try b.finish(.choice("address.place"),lesson:old,on:date))
        XCTAssertFalse(b.agenda(using:d.catalog,on:date).resumed)
        let current = try b.begin(using:d,on:date)
        XCTAssertEqual(current.item.id,"address.solve")
        XCTAssertTrue(try b.finish(.choice("address.solve"),lesson:current,on:date).success)
        XCTAssertEqual(b.attempts.map(\.senseID),["address.solve"])
    }

    func testDSTBoundaryAndOldNotebookMigration() throws {
        let d = try small()
        var b = try sample(d)
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(identifier:"America/New_York"))
        let before = try XCTUnwrap(cal.date(from:DateComponents(year:2026,month:3,day:8,hour:1)))
        let oldQ = try b.question(for:"address.place",using:d,on:before,calendar:cal)
        let past = try b.submit(.choice("address.place"),for:oldQ,on:before,calendar:cal)
        XCTAssertEqual(past.next.timeIntervalSince(cal.startOfDay(for:before)),23*3600,accuracy:1)
        var migrated = try JSONDecoder().decode(Notebook.self,from:JSONEncoder().encode(b))
        try migrated.configure(StudyPlan(mode:.exam,limit:5,preferred:0),using:d.catalog)
        let now = migrated.agenda(using:d.catalog,on:before,calendar:cal)
        XCTAssertEqual(now.today.count,1)
        XCTAssertFalse(now.queue.contains { $0.id == oldQ.id })
        XCTAssertEqual(migrated.agenda(using:d.catalog,on:past.next,calendar:cal).due.map(\.id),[oldQ.id])
    }
}
