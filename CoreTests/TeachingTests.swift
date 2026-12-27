import XCTest
import EchoCore

final class TeachingTests: XCTestCase {
    private func file(_ name: String) throws -> URL {
        let ext = name == "English" ? "elex" : "json"
        #if os(iOS)
        return try XCTUnwrap(Bundle.main.url(forResource:name,withExtension:ext))
        #else
        return URL(fileURLWithPath:"Resources/\(name).\(ext)")
        #endif
    }

    private func dictionary(exam: Data, supplement: Data? = nil) throws -> Reading {
        try Reading(data:Data(contentsOf:file("Starter")),supplement:supplement,
                    lexicon:Lexicon(url:file("English")),exam:exam)
    }

    func testTeachingRowsKeepOriginalDictionaryIdentity() throws {
        let reading = try dictionary(exam:Data(contentsOf:file("Exam")),
                                     supplement:Data(contentsOf:file("Learning")))
        let catalog = reading.catalog
        for (book,changed) in [(ExamBook.basic,100),(.advanced,20)] {
            var count = 0
            for item in catalog.entries(book) {
                let candidates = reading.lookup(item.term)
                XCTAssertTrue(candidates.contains(item),item.term)
                if let guide = catalog.targetDescription(for:item) {
                    XCTAssertFalse(guide.contains("可查看首字母"),item.term)
                }
                if item != candidates.first { count += 1 }
            }
            XCTAssertEqual(count,changed)
        }
        for (key,cue) in [("natural","自然的"), ("bankruptcy","倒闭"), ("bankrupt","破产的"),
                          ("stale","不新鲜的"), ("despite","尽管"), ("tidy","整齐的")] {
            let item = try XCTUnwrap(catalog.entries(.combined).first { $0.term == key })
            XCTAssertTrue(item.meaning.contains(cue),key)
            XCTAssertNotEqual(item.id,reading.lookup(key).first?.id)
        }
        XCTAssertEqual(catalog.entries(.basic).first?.id,"address.place")
    }

    func testChangingBookSenseDoesNotRelabelOldProgressOrResumeStaleCard() throws {
        let exam = Data(#"{"basic":["natural","stale"],"extensionWords":[]}"#.utf8)
        let current = try dictionary(exam:exam)
        // Reconstruct the two old book entries from the original first rows.
        let prior = try ["natural","stale"].map { try XCTUnwrap(current.lookup($0).first) }
        let old = try dictionary(exam:exam,supplement:JSONEncoder().encode(prior))
        XCTAssertEqual(old.catalog.entries(.basic),prior)
        let now = Date(timeIntervalSince1970:1_810_000_000)
        var notebook = Notebook()
        try notebook.configure(StudyPlan(mode:.exam,limit:2,preferred:0),using:old.catalog)
        let first = try notebook.begin(using:old,on:now)
        let flipped = try notebook.help(first,on:now)
        try notebook.finish(.rating(.known),lesson:flipped,on:now)
        notebook.pause(prior[0].id,paused:true)
        let pending = try notebook.begin(using:old,on:now)
        XCTAssertEqual(pending.item.sense,prior[1])
        var reopened = try JSONDecoder().decode(Notebook.self,from:JSONEncoder().encode(notebook))
        let agenda = reopened.agenda(using:current.catalog,on:now)
        XCTAssertFalse(agenda.resumed)
        XCTAssertEqual(agenda.learned,1)
        XCTAssertEqual(agenda.covered,0)
        XCTAssertEqual(agenda.fresh.count,1)
        let next = try reopened.begin(using:current,on:now)
        XCTAssertEqual(next.item.sense,current.catalog.entries(.basic).first)
        XCTAssertNotEqual(next.item.id,prior[0].id)
        XCTAssertThrowsError(try reopened.help(pending,on:now))
        XCTAssertTrue(reopened.study?.paused.contains(prior[0].id) == true)
        XCTAssertEqual(reopened.attempts.first?.detail?.sense,prior[0])
        XCTAssertNil(reopened.historyBySense[next.item.id])
    }

    func testMixedPlanSharesOnlyTheReviewedID() throws {
        let exam = Data(#"{"basic":["safe"],"extensionWords":[]}"#.utf8)
        let reading = try dictionary(exam:exam)
        let old = try XCTUnwrap(reading.lookup("safe").first)
        let target = try XCTUnwrap(reading.catalog.entries(.basic).first)
        XCTAssertNotEqual(old.id,target.id)
        var book = Notebook()
        let revision = try book.save(title:"Two senses",body:"The safe is locked. Keep safe.")
        for (index,item) in [old,target].enumerated() {
            let source = try revision.sentences[index].select(in:revision.id,from:1,to:1)
            try book.confirm(item.id,at:source,using:reading)
        }
        try book.configure(StudyPlan(limit:2,preferred:1),using:reading.catalog)
        let items = book.agenda(using:reading.catalog,on:Date()).fresh
        XCTAssertEqual(items.count,2)
        XCTAssertEqual(items.filter(\.inBook).map(\.id),[target.id])
        XCTAssertTrue(items.allSatisfy { $0.source != nil })
    }
}
