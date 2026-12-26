import XCTest
import EchoCore

final class ReadingTests: XCTestCase {
    private let sample = #"""
    {"title":"Sample","version":"d1.v1","entries":[
    {"id":"a","term":"bank","part":"n.","meaning":"银行","clue":"loan"},
    {"id":"b","term":"bank","part":"n.","meaning":"河岸","clue":"river"}],
    "examples":[{"id":"s","text":"They left the bank for the river bank.","surface":"bank","occurrence":1,"sense":"b"}]}
    """#

    func testLookupSeparatesSenses() throws {
        let reading = try Reading(data: Data(sample.utf8))
        XCTAssertEqual(reading.lookup("  BANK  ").map(\.id), ["a","b"])
        XCTAssertEqual(reading.lines.first?.sense.id, "b")
        XCTAssertEqual(reading.lookup("banking"), [])
        XCTAssertEqual(reading.terms, ["bank"])
    }

    func testStableAfterEditingGloss() throws {
        let text = sample.replacingOccurrences(of: "银行", with: "银行（金融机构）")
        let r = try Reading(data: Data(text.utf8))
        XCTAssertEqual(r.lookup("bank").first?.id, "a")
    }

    func testMalformedDataFailsClosed() throws {
        for (search, replacement, failure) in [
            (#""sense":"b""#, #""sense":"z""#, ReadingError.invalidReference),
            (#""id":"a""#, #""id":"b""#, .duplicateID),
            (#""occurrence":1"#, #""occurrence":3"#, .selectionNotFound),
            (#""version":"d1.v1""#, #""version":"""#, .invalidContent)
        ] {
            let json = sample.replacingOccurrences(of: search, with: replacement)
            XCTAssertThrowsError(try Reading(data: Data(json.utf8))) {
                XCTAssertEqual($0 as? ReadingError, failure)
            }
        }
    }

    func testInvalidJSONIsADecodingError() {
        XCTAssertThrowsError(try Reading(data: Data())) { error in
            XCTAssertTrue(error is DecodingError)
        }
    }

    func testAnchorSurvivesRoundTripWithUnicode() throws {
        let text = "📗 银行 Bank, banking, river bank."
        let a = try SourceAnchor(revision: "d.v1", sentence: "s", text: text, surface: "bank", occurrence: 1)
        let restored = try JSONDecoder().decode(SourceAnchor.self, from: JSONEncoder().encode(a))
        let range = try XCTUnwrap(restored.resolve(revision: "d.v1", sentence: "s", text: text))
        XCTAssertEqual(text[range], "bank")
        XCTAssertEqual(text[..<range.lowerBound], "📗 银行 Bank, banking, river ")
        XCTAssertNil(a.resolve(revision:"d.v2", sentence:"s", text:text))
        XCTAssertNil(a.resolve(revision:"d.v1", sentence:"z", text:text))
        XCTAssertNil(a.resolve(revision:"d.v1", sentence:"s", text:text + " "))
    }

    func testPhraseAndPunctuation() throws {
        let s = "“Take off”, not take office."
        let a = try SourceAnchor(revision: "v", sentence: "s", text: s, surface: "take off", occurrence: 0)
        let r = try XCTUnwrap(a.resolve(revision:"v", sentence:"s", text:s))
        XCTAssertEqual(s[r], "Take off")
        XCTAssertThrowsError(try SourceAnchor(revision:"v", sentence:"s", text:s, surface:"take off", occurrence:1))
        XCTAssertEqual(Reading.normalize("  TAKE \n off  "), "take off")
        XCTAssertNotEqual(Reading.normalize("résumé"), Reading.normalize("resume"))
    }
}
