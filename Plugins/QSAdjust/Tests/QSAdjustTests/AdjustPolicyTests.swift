import XCTest
@testable import QSAdjust

final class AdjustPolicyTests: XCTestCase {
    func testAsaAndRetry() {
        XCTAssertNil(AdjustPolicy.appleAdsStatus(fields: nil))
        XCTAssertNil(AdjustPolicy.appleAdsStatus(fields: ["attribution": 1]))
        XCTAssertEqual(AdjustPolicy.appleAdsStatus(fields: ["attribution": false]), false)
        XCTAssertEqual(AdjustPolicy.appleAdsStatus(fields: ["attribution": true]), true)
        XCTAssertEqual((0...6).map { AdjustPolicy.retryDelay(attempt: $0) }, [2, 5, 10, 20, 40, 60, 60])
    }

    func testAlreadyReported() {
        XCTAssertTrue(AdjustPolicy.shouldReport(history: false, stored: nil))
        XCTAssertTrue(AdjustPolicy.shouldReport(history: false, stored: false))
        XCTAssertFalse(AdjustPolicy.shouldReport(history: false, stored: true))
        XCTAssertFalse(AdjustPolicy.shouldReport(history: true, stored: false))
        XCTAssertFalse(AdjustPolicy.shouldReport(history: true, stored: true))
    }

    func testAcceptance() {
        let ok = Data(#"{"code":0}"#.utf8)
        XCTAssertTrue(AdjustPolicy.accepted(status: 200, data: ok))
        XCTAssertFalse(AdjustPolicy.accepted(status: 500, data: ok))
        for body in [#"{"code":false}"#, #"{"code":1}"#, "{}"] {
            XCTAssertFalse(AdjustPolicy.accepted(status: 200, data: Data(body.utf8)))
        }
    }
}
