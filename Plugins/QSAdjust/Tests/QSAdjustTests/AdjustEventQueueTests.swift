import XCTest
@testable import QSAdjust

final class AdjustEventQueueTests: XCTestCase {
    func testFlushOnceAndPreserveTransaction() {
        var queue = AdjustEventQueue()
        XCTAssertNil(queue.submit(event: ("first", nil)))
        XCTAssertNil(queue.submit(event: ("purchase", 123)))
        let events = queue.start()
        XCTAssertEqual(events.map(\.token), ["first", "purchase"])
        XCTAssertEqual(events.last?.transactionID, 123)
        XCTAssertTrue(queue.start().isEmpty)
        XCTAssertEqual(queue.submit(event: ("ready", nil))?.token, "ready")
    }

    func testExcludedSession() {
        var queue = AdjustEventQueue()
        _ = queue.submit(event: ("first", nil))
        queue.exclude()
        XCTAssertNil(queue.submit(event: ("next", nil)))
        XCTAssertTrue(queue.start().isEmpty)
    }
}
