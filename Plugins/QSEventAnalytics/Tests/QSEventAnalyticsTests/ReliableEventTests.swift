import Foundation
import SQLite3
import XCTest
@testable import QSEventAnalytics

final class ReliableEventTests: XCTestCase {
    /// Custom Funcs

    func testReceiptPreventsReplayUntilConsentCleanup() throws {
        let directory = try temporaryDirectory()
        let event = reliable(id: "cancel")
        let duplicate = reliable(id: "cancel")
        let api = try XCTUnwrap(event.api)
        do {
            let db = try EventDatabase.open(directory: directory)
            XCTAssertTrue(try db.insert(event, targets: [.api, .firebase]))
            XCTAssertFalse(try db.insert(duplicate))
            XCTAssertEqual(try db.status(api: api, eventID: "cancel"), .pending)
            try db.finishReliable(id: event.id, status: .confirmed)
        }
        let db = try EventDatabase.open(directory: directory)
        XCTAssertEqual(try db.status(api: api, eventID: "cancel"), .confirmed)
        XCTAssertFalse(try db.insert(duplicate))
        XCTAssertTrue(try db.pending(at: .greatestFiniteMagnitude).isEmpty)
        XCTAssertEqual(try db.pending(at: 0, target: .firebase).map { $0.record.id }, [event.id])
        try db.complete(id: event.id, target: .firebase)
        XCTAssertFalse(try db.contains(id: event.id))
        XCTAssertFalse(try db.insert(duplicate))
        XCTAssertNil(try db.status(api: api + "/other", eventID: "cancel"))
        try db.discard(targets: .all)
        XCTAssertNil(try db.status(api: api, eventID: "cancel"))
        XCTAssertTrue(try db.insert(duplicate))
    }

    func testDeferredHeadBlocksOnlyItsOwnGroupAndChannelAcrossReopen() throws {
        let directory = try temporaryDirectory()
        let first = reliable(id: "first")
        let next = reliable(id: "next")
        let other = reliable(id: "other")
        let ordinary = ExampleEvent.record()
        do {
            let db = try EventDatabase.open(directory: directory)
            try db.insert(first, targets: [.api, .firebase], enqueuedAt: 1, sequenceKey: "A")
            try db.insert(next, targets: [.api, .firebase], enqueuedAt: 2, sequenceKey: "A")
            try db.insert(other, enqueuedAt: 3, sequenceKey: "B")
            try db.insert(ordinary, enqueuedAt: 4)
            try db.complete(id: first.id, target: .firebase)
            try db.postpone(id: first.id, until: 100)
        }
        let db = try EventDatabase.open(directory: directory)
        XCTAssertEqual(try db.pending(at: 0, target: .firebase).map { $0.record.id }, [next.id])
        XCTAssertEqual(try db.nextDeadline(), 3)
        XCTAssertEqual(try db.pending(at: 99).map { $0.record.id }, [other.id, ordinary.id])
        try db.finishReliable(id: other.id, status: .confirmed)
        try db.complete(id: ordinary.id, target: .api)
        XCTAssertEqual(try db.nextDeadline(), 100)
        XCTAssertTrue(try db.pending(at: 99).isEmpty)
        XCTAssertEqual(try db.pending(at: 100).map { $0.record.id }, [first.id])
        try db.finishReliable(id: first.id, status: .rejected)
        XCTAssertEqual(try db.nextDeadline(), 2)
        XCTAssertEqual(try db.pending(at: 100).map { $0.record.id }, [next.id])
        XCTAssertFalse(try db.insert(reliable(id: "first")))
    }

    func testReceiptAndRemovalRollbackTogether() throws {
        let url = try temporaryDirectory().appendingPathComponent("rollback.sqlite")
        let db = try EventDatabase(url: url)
        let event = reliable(id: "rollback")
        try db.insert(event)
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        defer { sqlite3_close(handle) }
        XCTAssertEqual(sqlite3_exec(handle, """
            CREATE TRIGGER deny BEFORE UPDATE ON events BEGIN SELECT RAISE(ABORT,'busy'); END;
            """, nil, nil, nil), SQLITE_OK)
        XCTAssertThrowsError(try db.finishReliable(id: event.id, status: .confirmed))
        XCTAssertEqual(try db.status(api: XCTUnwrap(event.api), eventID: "rollback"), .pending)
        XCTAssertEqual(sqlite3_exec(handle, "DROP TRIGGER deny", nil, nil, nil), SQLITE_OK)
        try db.finishReliable(id: event.id, status: .confirmed)
        XCTAssertFalse(try db.contains(id: event.id))
    }

    func testUpgradeFromVersionTwoPreservesPendingPayloadAndGeneration() throws {
        let url = try temporaryDirectory().appendingPathComponent("previous.sqlite")
        var old = ExampleEvent.record()
        old.body = try ApiEventRequest.makeBody(record: old, userId: "sample", ip: "", country: "", city: "")
        let bytes = try JSONEncoder().encode(old).map { String(format: "%02x", $0) }.joined()
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(handle, """
            PRAGMA user_version=2;
            CREATE TABLE events(id TEXT PRIMARY KEY NOT NULL, snapshot BLOB NOT NULL,
                failures INTEGER NOT NULL DEFAULT 0, due REAL NOT NULL, targets INTEGER NOT NULL,
                generation INTEGER NOT NULL DEFAULT 0);
            CREATE TRIGGER remove_completed AFTER UPDATE OF targets ON events WHEN NEW.targets = 0
                BEGIN DELETE FROM events WHERE id = NEW.id; END;
            INSERT INTO events VALUES('\(old.id.uuidString)',X'\(bytes)',3,99,3,8);
            """, nil, nil, nil), SQLITE_OK)
        sqlite3_close(handle)
        let db = try EventDatabase(url: url)
        try db.discard(targets: .api, before: 8)
        XCTAssertEqual(try db.nextDeadline(), 99)
        let row = try XCTUnwrap(db.pending(at: 99).first)
        XCTAssertEqual(row.failures, 3)
        XCTAssertEqual(row.record.body, old.body)
        XCTAssertEqual(try db.pending(at: 0, target: .firebase).first?.record.id, old.id)
        XCTAssertTrue(try db.insert(reliable(id: "new")))
    }

    func testReliableValidationAndStop() async throws {
        let router = EventRouter(journal: CleanupJournal(directory: try temporaryDirectory()))
        for (id, key, type, expected) in [
            (" ", nil, QSApiEventType.click, QSEventAnalyticsError.invalidEvent),
            ("event", " ", .stateChange, .invalidEvent),
            ("event", "group", .pageIn, .invalidEvent),
            ("event", nil, .stateChange, .notInitialized)
        ] {
            do {
                _ = try await router.addReliable(eventID: id, sequenceKey: key, code: "change", name: "变化",
                                                 type: type, belongPage: nil, timestamp: nil, extra: nil)
                XCTFail()
            } catch { XCTAssertEqual(error as? QSEventAnalyticsError, expected) }
        }
        router.configure(config: .init(api: nil, firebase: .ready), systemVersion: "test")
        do {
            _ = try await router.status(eventID: "offline")
            XCTFail()
        } catch { XCTAssertEqual(error as? QSEventAnalyticsError, .notInitialized) }
        router.stop()
        do {
            _ = try await router.status(eventID: "offline")
            XCTFail()
        } catch { XCTAssertEqual(error as? QSEventAnalyticsError, .notInitialized) }
    }

    func testUnavailableStoreDoesNotUseDirectDelivery() async throws {
        let journal = CleanupJournal(directory: try temporaryDirectory())
        try FileManager.default.createDirectory(at: journal.directory.appendingPathComponent("QSEventAnalytics.sqlite"),
                                                withIntermediateDirectories: true)
        let manager = AnalyticsManager(journal: journal)
        let router = EventRouter(journal: journal)
        let commands = router.commands
        let worker = Task {
            for await command in commands { await manager.handle(command: command) }
        }
        defer { worker.cancel() }
        let server = try EventTestServer()
        let api = QSApiConfig(api: server.url, parameterNameModel: ExampleEvent.names())
        router.configure(config: .init(api: api, firebase: .waiting), systemVersion: "test")
        do {
            _ = try await router.addReliable(eventID: "unwritten", sequenceKey: nil, code: "change",
                                             name: "变化", type: .stateChange, belongPage: nil, timestamp: nil, extra: nil)
            XCTFail("存储故障不得返回已入队")
        } catch { XCTAssertEqual(error as? QSEventAnalyticsError, .database) }
        XCTAssertTrue(server.eventIDs.isEmpty)
        await manager.stop(sequence: journal.revision)
    }

    func testMismatchedReceiptKeyCannotConfirmAnotherEvent() throws {
        let url = try temporaryDirectory().appendingPathComponent("test.sqlite")
        let db = try EventDatabase(url: url)
        let event = reliable(id: "original")
        try db.insert(event)
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        defer { sqlite3_close(handle) }
        XCTAssertEqual(sqlite3_exec(handle, "UPDATE events SET receipt_key='wrong'", nil, nil, nil), SQLITE_OK)
        XCTAssertTrue(try db.pending(at: .greatestFiniteMagnitude).isEmpty)
        XCTAssertNil(try db.status(api: XCTUnwrap(event.api), eventID: "original"))
    }

    private func reliable(id: String) -> StoredEvent {
        var event = ExampleEvent.record(extra: ["event_id": .string(id)])
        event.reliableID = id
        return event
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock {
            UserDefaults.standard.removeObject(forKey: "QSEventAnalytics.cleanup.v2." + url.lastPathComponent)
            try? FileManager.default.removeItem(at: url)
        }
        return url
    }
}

extension ReliableEventTests {
    func testLoopbackRetryOrderingAndConcurrentReplayWhileFirebaseWaits() async throws {
        let server = try EventTestServer()
        let journal = CleanupJournal(directory: try temporaryDirectory())
        let router = EventRouter(journal: journal)
        let manager = AnalyticsManager(journal: journal)
        let api = QSApiConfig(api: server.url, parameterNameModel: ExampleEvent.names(),
                              ignoreFailedEventCodes: ["change"])
        router.configure(config: .init(api: api, firebase: .waiting), systemVersion: "test")
        let stream = router.commands
        let worker = Task {
            for await command in stream {
                if case .reliable(var record, let targets, let key, let completion) = command {
                    do {
                        // 预置合成请求体，走真实队列和回环 HTTP，避免读取设备标识或请求 IP 定位。
                        record.body = try ApiEventRequest.makeBody(record: record, userId: "offline", ip: "", country: "", city: "")
                        await manager.handle(command: .reliable(record, targets, key, completion))
                    } catch { completion.resume(throwing: error) }
                } else {
                    await manager.handle(command: command)
                }
            }
        }
        defer { worker.cancel() }
        let confirmed = expectation(description: "仅确认成功事件")
        confirmed.expectedFulfillmentCount = 3
        confirmed.assertForOverFulfill = true
        let observer = NotificationCenter.default.addObserver(forName: QSEventAnalytics.apiConfirmed,
                                                               object: nil, queue: nil) { note in
            XCTAssertNotEqual(note.object as? String, "reject")
            confirmed.fulfill()
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        @Sendable func enqueue(id: String, key: String) async throws -> QSReliableEventReceipt {
            try await router.addReliable(eventID: id, sequenceKey: key, code: "change", name: "变化",
                                         type: .stateChange, belongPage: nil, timestamp: 1234,
                                         extra: ["event_id": "must_be_replaced"])
        }
        try await withThrowingTaskGroup(of: QSReliableEventReceipt.self) { group in
            for _ in 0..<25 { group.addTask { try await enqueue(id: "cancel", key: "A") } }
            for try await receipt in group { XCTAssertEqual(receipt.status, .pending) }
        }
        _ = try await enqueue(id: "resume", key: "A")
        _ = try await enqueue(id: "reject", key: "B")
        _ = try await enqueue(id: "other", key: "B")
        await fulfillment(of: [confirmed], timeout: 15)
        XCTAssertEqual(server.eventIDs, ["cancel", "reject", "other", "cancel", "resume"])
        let rejected = try await router.status(eventID: "reject")
        XCTAssertEqual(rejected, .rejected)
        let accepted = try await enqueue(id: "cancel", key: "A")
        XCTAssertEqual(accepted.status, .confirmed)
        let repeated = try await enqueue(id: "reject", key: "B")
        XCTAssertEqual(repeated.status, .rejected)
        let db = try EventDatabase.open(directory: journal.directory)
        let pending = try db.pending(at: 0, target: .firebase)
        XCTAssertEqual(pending.map { $0.record.eventID }, ["cancel", "resume", "reject", "other"])
        XCTAssertNil(try db.nextDeadline())
        router.stop()
        for _ in 0..<100 where journal.blocksCollection {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertFalse(journal.blocksCollection)
        XCTAssertNil(try db.status(api: api.api, eventID: "cancel"))
        XCTAssertTrue(try db.pending(at: 0, target: .firebase).isEmpty)
    }
}
