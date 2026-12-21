import XCTest
import SQLite3
@testable import QSEventAnalytics

final class CleanupTests: XCTestCase {
    func testDestinationChangesButIgnoreListDoesNotInvalidateVersion() throws {
        let original = DeliveryConfiguration(api: config(), firebase: .ready)
        var ignored = DeliveryConfiguration(api: config(ignore: ["click_save"]), firebase: .ready)
        ignored.replace(previous: original)
        XCTAssertTrue(ignored.apiVersion === original.apiVersion)
        XCTAssertTrue(ignored.removal.isEmpty)
        var remapped = DeliveryConfiguration(api: config(first: "new_sid"), firebase: .ready)
        remapped.replace(previous: ignored)
        XCTAssertFalse(original.apiVersion.isActive)
        XCTAssertEqual(remapped.removal, .api)
        var moved = DeliveryConfiguration(api: config(url: "https://new.invalid", first: "new_sid"), firebase: .ready)
        moved.replace(previous: remapped)
        XCTAssertFalse(remapped.apiVersion.isActive)
        XCTAssertTrue(original.firebaseVersion === moved.firebaseVersion)
        XCTAssertEqual(moved.removal, .api)
    }

    func testRestartFiltersOldAPIAndPreservesOtherChannel() throws {
        let db = try EventDatabase.open(directory: temporaryDirectory())
        let otherURL = ExampleEvent.record()
        var otherKeys = ExampleEvent.record()
        otherKeys.bind(api: config(first: "new_sid"))
        var matching = ExampleEvent.record()
        matching.bind(api: config(ignore: ["old"]))
        try db.insert(otherURL, targets: [.api, .firebase])
        try db.insert(otherKeys, targets: .api)
        try db.insert(matching, targets: .api)
        try db.discardMismatchedAPI(config: config())
        XCTAssertEqual(try db.pending(at: .greatestFiniteMagnitude).map { $0.record.id }, [matching.id])
        XCTAssertEqual(try db.pending(at: 0, target: .firebase).map { $0.record.id }, [otherURL.id])
        XCTAssertFalse(try db.contains(id: otherKeys.id))
    }

    func testStopRecoversAfterFailedDeleteAcrossManagerRestart() async throws {
        let directory = temporaryDirectory()
        let journal = CleanupJournal(directory: directory)
        let db = try EventDatabase.open(directory: directory)
        let row = ExampleEvent.record()
        try db.insert(row, targets: .unbound)
        let path = directory.appendingPathComponent("QSEventAnalytics.sqlite")
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path.path, &handle), SQLITE_OK)
        defer { sqlite3_close(handle) }
        XCTAssertEqual(sqlite3_exec(handle, """
            CREATE TRIGGER deny BEFORE DELETE ON events BEGIN SELECT RAISE(ABORT,'denied'); END
            """, nil, nil, nil), SQLITE_OK)
        let sequence = journal.request(targets: .all)
        await AnalyticsManager(journal: journal).stop(sequence: sequence)
        XCTAssertTrue(journal.blocksCollection)
        XCTAssertTrue(try db.contains(id: row.id))
        let recovered = CleanupJournal(directory: directory)
        XCTAssertTrue(recovered.blocksCollection)
        XCTAssertEqual(recovered.blockedTargets, .all)
        XCTAssertEqual(sqlite3_exec(handle, "DROP TRIGGER deny", nil, nil, nil), SQLITE_OK)
        let manager = AnalyticsManager(journal: recovered)
        var next = DeliveryConfiguration(api: nil, firebase: .waiting)
        next.sequence = recovered.revision
        try await manager.configure(config: next)
        XCTAssertFalse(try db.contains(id: row.id))
        XCTAssertFalse(recovered.blocksCollection)
        XCTAssertTrue(CleanupJournal(directory: directory).blockedTargets.isEmpty)
    }

    func testCleanupMarkerFailureRemainsBlocked() throws {
        let location = temporaryDirectory()
        let defaults = try XCTUnwrap(UnwritableDefaults(suiteName: location.lastPathComponent))
        defer { defaults.removePersistentDomain(forName: location.lastPathComponent) }
        let journal = CleanupJournal(directory: location, defaults: defaults)
        let sequence = journal.request(targets: .all)
        XCTAssertTrue(journal.blocksCollection)
        XCTAssertThrowsError(try journal.finish(target: .all, version: sequence))
        XCTAssertTrue(journal.blocksCollection)
    }

    func testOlderCommandCannotRemoveNewerCleanupMarker() throws {
        let journal = CleanupJournal(directory: temporaryDirectory())
        let first = journal.request(targets: .api)
        let second = journal.request(targets: .all)
        try journal.finish(target: .api, version: first)
        XCTAssertTrue(CleanupJournal(directory: journal.directory).blocksCollection)
        try journal.finish(target: .all, version: second)
        XCTAssertFalse(CleanupJournal(directory: journal.directory).blocksCollection)
    }

    func testQueuedInvalidConfigurationStillPurgesUnboundRows() async throws {
        let journal = CleanupJournal(directory: temporaryDirectory())
        let db = try EventDatabase.open(directory: journal.directory)
        let router = EventRouter(journal: journal)
        let manager = AnalyticsManager(journal: journal)
        var stream = router.commands.makeAsyncIterator()
        try db.insert(ExampleEvent.record(), targets: .unbound)
        router.configure(config: DeliveryConfiguration(api: nil, firebase: .disabled), systemVersion: "os")
        router.configure(config: DeliveryConfiguration(api: config(), firebase: .waiting), systemVersion: "os")
        guard case .configure(let invalid, _) = await stream.next(),
              case .configure(let valid, _) = await stream.next() else { return XCTFail() }
        XCTAssertFalse(invalid.apiVersion.isActive)
        XCTAssertFalse(invalid.firebaseVersion.isActive)
        do { try await manager.configure(config: invalid) }
        catch { XCTAssertEqual(error as? QSEventAnalyticsError, .configurationSuperseded) }
        XCTAssertTrue(try db.pending(at: 0, target: .unbound).isEmpty)
        try await manager.configure(config: valid)
        XCTAssertNil(try db.nextDeadline())
        XCTAssertTrue(try db.pending(at: 0, target: .firebase).isEmpty)
    }

    private final class UnwritableDefaults: UserDefaults, @unchecked Sendable {
        override func synchronize() -> Bool { false }
    }

    private func temporaryDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock {
            UserDefaults.standard.removeObject(forKey: "QSEventAnalytics.cleanup.v2." + directory.lastPathComponent)
            try? FileManager.default.removeItem(at: directory)
        }
        return directory
    }

    private func config(url: String = "https://same.invalid", first: String = "sid", ignore: Set<String> = []) -> QSApiConfig {
        QSApiConfig(api: url, parameterNameModel: ExampleEvent.names(first: first), ignoreFailedEventCodes: ignore)
    }
}
