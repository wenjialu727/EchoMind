import XCTest
import EchoCore

final class ResourceTests: XCTestCase {
    func testBundledReading() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Starter", withExtension: "json"))
        let reading = try Reading(data: Data(contentsOf: url))
        XCTAssertEqual(reading.terms, ["bank", "take off"])
        XCTAssertEqual(reading.lines.map(\.sense.meaning), ["河岸", "银行", "起飞", "脱下"])
        for line in reading.lines {
            XCTAssertEqual(line.prefix + line.marked + line.suffix, line.anchor.snapshot)
            XCTAssertEqual(reading.lookup(line.marked).count, 2)
        }
    }
}
