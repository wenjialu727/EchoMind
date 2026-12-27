import XCTest
import EchoCore

final class MediaTests: XCTestCase {
    func testHalfSecondBoundaryUsesTimestampPrecision() throws {
        for tick in 0...1795 {
            let start = Double(tick) / 10
            let end = Double(tick + 5) / 10
            let range = try ListeningRange(start:start,end:end,duration:180)
            XCTAssertEqual(range.start,start)
            XCTAssertEqual(range.end,end)
            XCTAssertThrowsError(try ListeningRange(start:start,end:end - 0.000_001,duration:180))
        }
        XCTAssertNoThrow(try ListeningRange(start:0.07,end:0.57,duration:1))
        XCTAssertThrowsError(try ListeningRange(start:0.7,end:1.2,duration:1.199))
        XCTAssertThrowsError(try ListeningRange(start:0.2,end:.infinity,duration:180))
    }

    func testListeningSegmentAndOldTranscriptSurviveCorrections() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:url) }
        var file = try NotebookFile(url:url)
        let raw = "At the Bank."
        let track = try AudioTrack(duration:18.8,suffix:"M4A")
        let doc = try file.update { try $0.imported(title:"Audio",raw:raw,corrected:"At the bank.",kind:.audio,media:.audio(track)) }
        XCTAssertEqual(doc.number,2)
        let selected = try ListeningRange(start:2.1,end:6.3,duration:track.duration)
        try file.update { try $0.setSegment(selected,document:doc.document) }
        _ = try file.update { try $0.save(title:"Edit",body:"My bank is closed.",editing:doc) }
        let loaded = try NotebookFile(url:url).book
        XCTAssertEqual(loaded.media?[doc.document]?.track?.segment,selected)
        XCTAssertEqual(loaded.history(doc.document).last?.body,raw)
        XCTAssertEqual(loaded.latest.first?.origin,.audio)
        XCTAssertEqual(selected.restartIfNeeded(6.3),2.1)
        XCTAssertEqual(selected.restartIfNeeded(0),2.1)
        XCTAssertEqual(selected.restartIfNeeded(5),5)
        try file.update { try $0.setSegment(nil,document:doc.document) }
        XCTAssertNil(try NotebookFile(url:url).book.media?[doc.document]?.track?.segment)
    }

    func testMalformedAttachmentDoesNotCreateOrReplaceMaterial() throws {
        var book = Notebook()
        _ = try book.save(title:"Keep",body:"Keep this.")
        let before = book
        XCTAssertThrowsError(try book.imported(title:"",raw:"One.",corrected:"",kind:.audio,
                                              media:.audio(AudioTrack(duration:4,suffix:"wav"))))
        XCTAssertThrowsError(try book.imported(title:"",raw:"One.",corrected:"Two.",kind:.audio))
        XCTAssertThrowsError(try book.imported(title:"",raw:"One.",corrected:"Two.",kind:.pdf,
                                              media:.audio(AudioTrack(duration:4,suffix:"aiff"))))
        XCTAssertEqual(book,before)
        XCTAssertThrowsError(try AudioTrack(duration:181,suffix:"mp3"))
        XCTAssertThrowsError(try AudioTrack(duration:5,suffix:"../secret"))
        XCTAssertThrowsError(try ListeningRange(start:.nan,end:2,duration:12))
        XCTAssertThrowsError(try ListeningRange(start:2,end:2.4,duration:12))
        XCTAssertThrowsError(try ListeningRange(start:0,end:14,duration:12))
    }

    func testPDFPageOrderLengthAndUnusableScans() throws {
        XCTAssertThrowsError(try PDFPages(first:0,last:2,count:2))
        XCTAssertThrowsError(try PDFPages(first:1,last:13,count:16))
        XCTAssertThrowsError(try PDFPages(first:2,last:1,count:2))
        let pages = try PDFPages(first:2,last:3,count:8)
        XCTAssertEqual(try pages.body([" Page two.","Page three.\n"]),"Page two.\n\nPage three.")
        XCTAssertThrowsError(try pages.body(["Page two."," "]))
        XCTAssertThrowsError(try pages.body([String(repeating:"word ",count:4000),"Text"]))
        var book = Notebook()
        let v = try book.imported(title:"",raw:"One.",corrected:"Two.",kind:.pdf,media:.pdf(pages))
        XCTAssertEqual(book.media?[v.document],.pdf(pages))
        XCTAssertEqual(book.history(v.document).count,2)
        XCTAssertThrowsError(try book.setSegment(nil,document:v.document))
    }

    func testReferenceChecksWordAndLimitsRequest() throws {
        XCTAssertNil(EnglishReference.endpoint("More than one word."))
        XCTAssertNil(EnglishReference.endpoint("bank?note=private"))
        XCTAssertEqual(EnglishReference.endpoint("APPLE")?.lastPathComponent,"apple")
        let data = Data(#"[{"word":"bank","meanings":[{"partOfSpeech":"noun","definitions":[{"definition":"The edge of a river."}]}],"sourceUrls":["https://example.org"]}]"#.utf8)
        let entry = try EnglishReference.parse(data,term:"Bank")
        XCTAssertNil(entry.source)
        XCTAssertEqual(entry.glosses,["noun · The edge of a river."])
        XCTAssertThrowsError(try EnglishReference.parse(data,term:"apple"))
        XCTAssertThrowsError(try EnglishReference.parse(Data(),term:"bank"))
    }
}
