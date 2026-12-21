import XCTest
import SQLite3
@testable import QSEventAnalytics

final class EventDatabaseTests: XCTestCase {
    func testInterruptedFirstSendAndDuplicateProtection() throws {
        let url = databaseURL()
        let record = ExampleEvent.record()
        do {
            let db = try EventDatabase(url: url)
            try db.insert(record, enqueuedAt: 42)
            XCTAssertFalse(try db.insert(record))
            XCTAssertEqual(try db.nextDeadline(), 42)
            XCTAssertEqual(try db.pending(at: 1000).count, 1)
        }
        let reopened = try EventDatabase(url: url)
        let rows = try reopened.pending(at: 42)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.record.id, record.id)
        XCTAssertEqual(rows.first?.record.event, record.event)
        XCTAssertNil(rows.first?.record.body)
        try reopened.complete(id: record.id, target: .api)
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

    func testUpgradeDropsUnversionedRowsExactlyOnce() throws {
        let url = databaseURL()
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        let sql = """
            CREATE TABLE events(id TEXT PRIMARY KEY, snapshot BLOB, failures INTEGER, due REAL);
            INSERT INTO events VALUES('legacy', X'00', 1, 0);
            """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_close(db), SQLITE_OK)
        let newRecord = ExampleEvent.record()
        do {
            let migrated = try EventDatabase(url: url)
            XCTAssertNil(try migrated.nextDeadline())
            try migrated.insert(newRecord)
        }
        let reopened = try EventDatabase(url: url)
        XCTAssertTrue(try reopened.contains(id: newRecord.id))
    }

    func testOverdueRetryPrecedesFloodOfNewEvents() throws {
        let db = try EventDatabase(url: databaseURL())
        let old = ExampleEvent.record()
        try db.insert(old, enqueuedAt: 10)
        try db.postpone(id: old.id, until: 20)
        for _ in 0..<100 { try db.insert(ExampleEvent.record(), enqueuedAt: 21) }
        XCTAssertTrue(try db.pending(at: 19).isEmpty)
        let rows = try db.pending(at: 21)
        XCTAssertEqual(rows.count, 50)
        XCTAssertEqual(rows.first?.record.id, old.id)
        XCTAssertEqual(rows.first?.failures, 1)
    }

    func testChannelRemovalPreservesOtherChannelAndStopDeletesAll() throws {
        let db = try EventDatabase(url: databaseURL())
        let both = ExampleEvent.record()
        let api = ExampleEvent.record()
        let waiting = ExampleEvent.record()
        try db.insert(both, targets: [.api, .firebase])
        try db.insert(api, targets: .api)
        try db.insert(waiting, targets: .unbound)
        try db.discard(targets: .api)
        XCTAssertFalse(try db.contains(id: api.id))
        XCTAssertNil(try db.nextDeadline())
        XCTAssertEqual(try db.pending(at: 0, target: .firebase).first?.record.id, both.id)
        try db.discard(targets: .firebase)
        XCTAssertFalse(try db.contains(id: both.id))
        XCTAssertTrue(try db.contains(id: waiting.id))
        try db.discard(targets: [.api, .firebase, .unbound])
        XCTAssertFalse(try db.contains(id: waiting.id))
    }

    func testUnavailableChannelsAndInitializationOrder() throws {
        let db = try EventDatabase(url: databaseURL())
        let records = (0..<4).map { _ in ExampleEvent.record() }
        for record in records { try db.insert(record, targets: .unbound) }
        for (index, record) in records.enumerated().reversed() {
            try db.bind(record: record, targets: index == 0 ? [] : .api)
        }
        XCTAssertTrue(try db.pending(at: 0, target: .unbound).isEmpty)
        XCTAssertEqual(try db.pending(at: .greatestFiniteMagnitude).map { $0.record.id }, records.dropFirst().map(\.id))
        XCTAssertTrue(try db.pending(at: 0, target: .firebase).isEmpty)
    }

    func testOneRowAcrossInitializationRestartAndHundredRetries() throws {
        let url = databaseURL()
        var record = ExampleEvent.record()
        record.api = nil
        record.names = nil
        do {
            let db = try EventDatabase(url: url)
            try db.insert(record, targets: .unbound)
            XCTAssertNil(try db.nextDeadline())
            XCTAssertEqual(try db.pending(at: 0, target: .unbound).count, 1)
        }
        do {
            let db = try EventDatabase(url: url)
            let saved = try XCTUnwrap(db.pending(at: 0, target: .unbound).first?.record)
            XCTAssertEqual(saved.id, record.id)
            record.bind(api: QSApiConfig(api: "https://example.invalid", parameterNameModel: ExampleEvent.names()))
            try db.bind(record: record, targets: [.api, .firebase])
            XCTAssertTrue(try db.pending(at: 0, target: .unbound).isEmpty)
            for i in 1...100 { try db.postpone(id: record.id, until: Double(i)) }
            XCTAssertTrue(try db.pending(at: 99).isEmpty)
            XCTAssertEqual(try db.pending(at: 0, target: .firebase).map { $0.record.id }, [record.id])
            try db.complete(id: record.id, target: .firebase)
            try db.bind(record: record, targets: [.api, .firebase])
        }
        let db = try EventDatabase(url: url)
        XCTAssertTrue(try db.pending(at: 0, target: .firebase).isEmpty)
        let rows = try db.pending(at: 100)
        XCTAssertEqual(rows.map { $0.record.id }, [record.id])
        XCTAssertEqual(rows.first?.failures, 100)
        try db.complete(id: record.id, target: .api)
        XCTAssertNil(try db.nextDeadline())
        XCTAssertTrue(try db.insert(record))
    }

    func testAPIFinishedWhileFirebaseWaiting() throws {
        let db = try EventDatabase(url: databaseURL())
        let record = ExampleEvent.record()
        try db.insert(record, targets: [.api, .firebase])
        try db.complete(id: record.id, target: .api)
        XCTAssertNil(try db.nextDeadline())
        XCTAssertEqual(try db.pending(at: 0, target: .firebase).count, 1)
        XCTAssertFalse(try db.insert(record))
        try db.complete(id: record.id, target: .firebase)
        XCTAssertTrue(try db.insert(record))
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
        for row in batch { try db.complete(id: row.record.id, target: .api) }
        let rest = try db.pending(at: Date().timeIntervalSince1970)
        XCTAssertEqual(rest.map { $0.record.id }, Array(ids.suffix(5)))
    }

    func testConsecutiveDamagedBatchesDoNotHideValidRows() throws {
        let url = databaseURL()
        let db = try EventDatabase(url: url)
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        defer { sqlite3_close(handle) }
        for target: DeliveryTargets in [.unbound, .firebase, .api] {
            let sql = """
                WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<100)
                INSERT INTO events(id,snapshot,due,targets) SELECT 'bad-'||i, X'00', 0, \(target.rawValue) FROM n;
                """
            XCTAssertEqual(sqlite3_exec(handle, sql, nil, nil, nil), SQLITE_OK)
            let mismatch = ExampleEvent.record(extra: ["event_id": "wrong"])
            let valid = ExampleEvent.record()
            try db.insert(mismatch, targets: target, enqueuedAt: 1)
            try db.insert(valid, targets: target, enqueuedAt: 2)
            XCTAssertEqual(try db.pending(at: 3, target: target).map { $0.record.id }, [valid.id])
            XCTAssertFalse(try db.contains(id: mismatch.id))
            try db.complete(id: valid.id, target: target)
        }
    }

    func testFailedDamagedRowDeletionStopsBatch() throws {
        let url = databaseURL()
        let db = try EventDatabase(url: url)
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        defer { sqlite3_close(handle) }
        XCTAssertEqual(sqlite3_exec(handle, """
            INSERT INTO events(id,snapshot,due,targets) VALUES('bad',X'00',0,1);
            CREATE TRIGGER deny BEFORE DELETE ON events BEGIN SELECT RAISE(IGNORE); END;
            """, nil, nil, nil), SQLITE_OK)
        XCTAssertThrowsError(try db.pending(at: 1))
        XCTAssertEqual(sqlite3_exec(handle, "DROP TRIGGER deny", nil, nil, nil), SQLITE_OK)
        XCTAssertTrue(try db.pending(at: 1).isEmpty)
    }

    func testRequestBodyUsesOriginalMappingAndDropsWholeDamagedRecord() throws {
        let db = try EventDatabase(url: databaseURL())
        var valid = ExampleEvent.record()
        valid.body = try ApiEventRequest.makeBody(record: valid, userId: "u", ip: "", country: "", city: "")
        for text in ["not-json", "[]", "{}", #"{"content":null}"#, #"{"content":"invalid"}"#,
                     #"{"content":"{}"}"#, #"{"content":"{\"event_id\":\"bad\"}"}"#] {
            var row = ExampleEvent.record()
            row.body = Data(text.utf8)
            try db.insert(row, targets: [.api, .firebase])
        }
        var mismatch = ExampleEvent.record()
        mismatch.body = valid.body
        try db.insert(mismatch, targets: [.api, .firebase])
        try db.insert(valid, targets: [.api, .firebase])
        let rows = try db.pending(at: .greatestFiniteMagnitude)
        XCTAssertEqual(rows.map { $0.record.id }, [valid.id])
        XCTAssertEqual(rows.first?.record.body, valid.body)
        XCTAssertEqual(try db.pending(at: 0, target: .firebase).map { $0.record.id }, [valid.id])
    }

    func testCleanupBoundaryKeepsLaterRows() throws {
        let db = try EventDatabase(url: databaseURL())
        let before = ExampleEvent.record()
        let after = ExampleEvent.record()
        try db.insert(before, targets: [.api, .firebase], generation: 4)
        try db.insert(after, targets: [.api, .firebase], generation: 5)
        try db.discard(targets: .api, before: 5)
        try db.discard(targets: .api, before: 5)
        XCTAssertEqual(try db.pending(at: .greatestFiniteMagnitude).map { $0.record.id }, [after.id])
        XCTAssertEqual(try db.pending(at: 0, target: .firebase).count, 2)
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
