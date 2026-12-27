import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import EchoCore

final class ContextFailureTests: XCTestCase {
    func testBridgeValidationTimeoutAndServiceErrorsStayDistinct() {
        XCTAssertNoThrow(try ContextClient.checkStatus(200))
        let cases: [(Int, ContextFailure)] = [
            (422, .invalidResponse), (504, .timedOut), (408, .timedOut),
            (503, .serviceUnavailable), (429, .serviceUnavailable), (302, .serviceUnavailable)
        ]
        for (status, expected) in cases {
            XCTAssertThrowsError(try ContextClient.checkStatus(status)) { error in
                XCTAssertEqual(error as? ContextFailure, expected)
            }
        }
    }

    func testCancelledRequestsDoNotReportConnectionFailures() {
        XCTAssertTrue(ContextClient.transportError(CancellationError()) is CancellationError)
        XCTAssertTrue(ContextClient.transportError(URLError(.cancelled)) is CancellationError)
        XCTAssertEqual(ContextClient.transportError(URLError(.timedOut)) as? ContextFailure, .timedOut)
        XCTAssertEqual(ContextClient.transportError(URLError(.cannotConnectToHost)) as? ContextFailure, .unavailable)
    }

    func testRecoveryMatchesTheActionAndNeverMislabelsRejectedOutputAsOffline() throws {
        let sentence = "Look at the river bank."
        let anchor = try SourceAnchor(revision:"v",sentence:"s",text:sentence,surface:"bank",occurrence:0)
        let selection = ContextRequest(anchor)
        let translation = ContextRequest(sentence:sentence)
        for failure in [ContextFailure.invalidResponse, .timedOut, .serviceUnavailable, .unavailable] {
            XCTAssertTrue(failure.message(for:selection).contains("手选释义"))
            XCTAssertFalse(failure.message(for:translation).contains("手选"))
            XCTAssertTrue(failure.message(for:translation).contains("继续阅读"))
            XCTAssertEqual(failure.message(for:selection).contains("连不上"),failure == .unavailable)
        }
        XCTAssertTrue(ContextFailure.invalidResponse.message(for:selection).contains("可靠"))
        XCTAssertTrue(ContextFailure.timedOut.message(for:translation).contains("超时"))
    }
}
