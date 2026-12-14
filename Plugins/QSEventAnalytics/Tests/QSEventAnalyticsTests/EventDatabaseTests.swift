import XCTest
@testable import QSEventAnalytics

final class EventDatabaseTests: XCTestCase {
    func testInterruptedFirstSendAndDuplicateProtection() throws {
        let url = databaseURL()
        let record = ExampleEvent.record()
        do {
            let db = try EventDatabase(url: url)
            try db.insert(record)
            XCTAssertThrowsError(try db.insert(record))
            XCTAssertNil(try db.nextDeadline())
            XCTAssertTrue(try db.pending(at: 1000).isEmpty)
        }
        let reopened = try EventDatabase(url: url)
        let rows = try reopened.pending(at: 1)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.record.id, record.id)
        XCTAssertEqual(rows.first?.record.event, record.event)
        XCTAssertNil(rows.first?.record.body)
        try reopened.delete(id: record.id)
        XCTAssertNil(try reopened.nextDeadline())
    }

    func testRetryPreservesOriginalBodyAndDestination() throws {
        let url = databaseURL()
        var record = ExampleEvent.record(extra: ["source": "banner"])
        do {
            let db = try EventDatabase(url: url)
            try db.insert(record)
            record.body = try ApiEventRequest.makeBody(record: record, userId: "first", ip: "", country: "", city: "")
            try db.update(record)
            try db.postpone(id: record.id, until: 25)
            XCTAssertEqual(try db.nextDeadline(), 25)
            XCTAssertTrue(try db.pending(at: 24).isEmpty)
        }
        let db = try EventDatabase(url: url)
        let row = try XCTUnwrap(db.pending(at: 25).first)
        XCTAssertEqual(row.failures, 1)
        XCTAssertEqual(row.record.id, record.id)
        XCTAssertEqual(row.record.body, record.body)
        XCTAssertEqual(row.record.api, record.api)
        XCTAssertEqual(row.record.event.sessionId, "original")
        try db.postpone(id: record.id, until: 35)
        let rows = try db.pending(at: 100_000_000)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.failures, 2)
    }

    func testBatchesAndNoExpiry() throws {
        let db = try EventDatabase(url: databaseURL())
        var ids = [UUID]()
        for _ in 0..<55 {
            let record = ExampleEvent.record()
            ids.append(record.id)
            try db.insert(record)
            try db.postpone(id: record.id, until: 1)
        }
        let batch = try db.pending(at: Date().timeIntervalSince1970)
        XCTAssertEqual(batch.map { $0.record.id }, Array(ids.prefix(50)))
        for row in batch { try db.delete(id: row.record.id) }
        let rest = try db.pending(at: Date().timeIntervalSince1970)
        XCTAssertEqual(rest.map { $0.record.id }, Array(ids.suffix(5)))
    }

    func testDatabaseOpenFailure() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("missing.sqlite")
        XCTAssertThrowsError(try EventDatabase(url: url))
    }

    private func databaseURL() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
}
