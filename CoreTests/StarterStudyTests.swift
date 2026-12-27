import XCTest
import EchoCore

final class StarterStudyTests: XCTestCase {
    private func sample(_ title: String = "At the river") throws -> Reading {
        try Reading(data:Data("""
        {"title":"\(title)","version":"v1","entries":[
          {"id":"shore","term":"bank","part":"n.","meaning":"河岸","clue":"river"},
          {"id":"finance","term":"bank","part":"n.","meaning":"银行","clue":"money"},
          {"id":"fly","term":"take off","part":"v.","meaning":"起飞","clue":"plane"}
        ],"examples":[
          {"id":"walk","text":"We sat on the bank.","sense":"shore","surface":"bank","occurrence":0},
          {"id":"pay","text":"I went to the bank.","sense":"finance","surface":"bank","occurrence":0},
          {"id":"go","text":"Planes take off.","sense":"fly","surface":"take off","occurrence":0}
        ]}
        """.utf8))
    }

    func testOneEditionTwoMeaningsAndPhraseKeepFirstVersionAfterEditing() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:url) }
        var file = try NotebookFile(url:url)
        let text = try sample()
        try file.update { try $0.collectExample("walk",in:text) }
        let original = try XCTUnwrap(file.book.latest.first)
        try file.update { try $0.save(title:"Edited",body:"The crossing.",editing:original) }
        for id in ["pay","go","walk","pay"] {
            try file.update { try $0.collectExample(id,in:text) }
        }
        let book = try NotebookFile(url:url).book
        XCTAssertEqual(book.latest.count,1)
        XCTAssertEqual(book.history(original.document).count,2)
        XCTAssertEqual(Set(book.cards.map(\.id)),["shore","finance","fly"])
        XCTAssertEqual(book.marks.count,3)
        XCTAssertTrue(book.marks.allSatisfy { original.resolves($0.source) })
        XCTAssertEqual(book.starterMark("go",in:text)?.source.selected,"take off")
        XCTAssertEqual(book.agenda(using:text.catalog,on:Date()).due.count,3)
    }

    func testPreviewLeavesPersonalChangesAndUnrelatedTitlesAlone() throws {
        let text = try sample()
        var book = Notebook()
        try book.save(title:text.title,body:"My unrelated text.")
        XCTAssertThrowsError(try book.collectExample("absent",in:text))
        XCTAssertEqual(book.latest.count,1)
        try book.collectExample("walk",in:text)
        let source = try XCTUnwrap(book.starterMark("walk",in:text)?.source)
        try book.define("岸边",at:source,using:text)
        try book.collectExample("walk",in:text)
        XCTAssertEqual(book.starterMark("walk",in:text)?.sense.meaning,"岸边")
        XCTAssertEqual(book.latest.count,2)
        book.unmark(source)
        try book.collectExample("walk",in:text)
        XCTAssertEqual(book.cards.count,1)
        XCTAssertEqual(book.starterMark("walk",in:text)?.sense.meaning,"河岸")
    }
}
