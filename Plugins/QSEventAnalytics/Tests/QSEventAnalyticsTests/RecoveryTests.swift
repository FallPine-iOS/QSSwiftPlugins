import XCTest
import SQLite3
@testable import QSEventAnalytics

final class RecoveryTests: XCTestCase {
    func testIndependentAcknowledgementAndSameScopeReplacement() throws {
        let journal = freshJournal()
        let first = journal.request(targets: .api)
        let other = journal.request(targets: .firebase)
        try journal.finish(target: .api, version: first)
        let restored = CleanupJournal(directory: journal.directory)
        XCTAssertEqual(restored.blockedTargets, .firebase)
        let latest = restored.request(targets: .firebase)
        try restored.finish(target: .firebase, version: other)
        XCTAssertEqual(restored.blockedTargets, .firebase)
        try restored.finish(target: .firebase, version: latest)
        XCTAssertTrue(CleanupJournal(directory: journal.directory).blockedTargets.isEmpty)
    }

    func testGlobalCleanupPrecedesNewerChannelAndProtectsNewRows() throws {
        let journal = freshJournal()
        let global = journal.request(targets: .all)
        let later = journal.request(targets: .api)
        XCTAssertTrue(journal.blocksCollection)
        try journal.finish(target: .all, version: global)
        XCTAssertEqual(journal.blockedTargets, .api)
        try journal.finish(target: .api, version: later)
        XCTAssertTrue(journal.blockedTargets.isEmpty)
    }

    func testLegacyMarkerImportedOnlyOnce() throws {
        let directory = freshJournal().directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let marker = directory.appendingPathComponent("pending-cleanup")
        try Data([2]).write(to: marker)
        let journal = CleanupJournal(directory: directory)
        XCTAssertEqual(journal.blockedTargets, .firebase)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
        XCTAssertEqual(CleanupJournal(directory: directory).blockedTargets, .firebase)
    }

    func testDirectOnlyModeAndPartialCleanupFailure() async throws {
        let journal = freshJournal()
        try FileManager.default.createDirectory(at: journal.directory.appendingPathComponent("QSEventAnalytics.sqlite"),
                                                withIntermediateDirectories: true)
        let manager = AnalyticsManager(journal: journal)
        var config = DeliveryConfiguration(api: api, firebase: .ready)
        try await manager.configure(config: config)
        config.sequence = journal.request(targets: .firebase)
        try await manager.configure(config: config)
        XCTAssertEqual(journal.blockedTargets, .firebase)
        XCTAssertFalse(journal.blocksCollection)
        config.sequence = journal.request(targets: .api)
        do {
            try await manager.configure(config: config)
            XCTFail("两个目标都在等待清理")
        } catch {
            XCTAssertEqual(error as? QSEventAnalyticsError, .cleanupFailed)
        }
        let stopped = journal.request(targets: .all)
        await manager.stop(sequence: stopped)
        XCTAssertTrue(journal.blocksCollection)
    }

    func testAwaitReadinessAfterStopThenAcceptFirstEvent() async throws {
        let journal = freshJournal()
        let router = EventRouter(journal: journal)
        let manager = AnalyticsManager(journal: journal)
        let db = try EventDatabase.open(directory: journal.directory)
        let old = ExampleEvent.record()
        try db.insert(old, targets: .unbound)
        router.stop()
        let commands = router.commands
        let consumer = Task {
            for await command in commands {
                switch command {
                case .stop(let version): await manager.stop(sequence: version)
                case .configure(let config, let completion):
                    do {
                        try await manager.configure(config: config)
                        completion?.resume()
                    } catch { completion?.resume(throwing: error) }
                case .submit(let row, let targets):
                    return row.event.code == "app_launch" && targets == .api
                }
            }
            return false
        }
        defer { consumer.cancel() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            router.configure(config: .init(api: api, firebase: .disabled), systemVersion: "os", readiness: continuation)
        }
        XCTAssertFalse(journal.blocksCollection)
        XCTAssertFalse(try db.contains(id: old.id))
        router.add(code: "app_launch", name: "冷启动", type: .appLaunch, belongPage: nil, timestamp: nil, extra: nil)
        router.add(code: "click_sentinel", name: "结束", type: .click, belongPage: nil, timestamp: nil, extra: nil)
        let received = await consumer.value
        XCTAssertTrue(received)
    }

    private func freshJournal() -> CleanupJournal {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock {
            UserDefaults.standard.removeObject(forKey: "QSEventAnalytics.cleanup.v2." + directory.lastPathComponent)
            try? FileManager.default.removeItem(at: directory)
        }
        return CleanupJournal(directory: directory)
    }

    private var api: QSApiConfig {
        QSApiConfig(api: "https://example.invalid", parameterNameModel: ExampleEvent.names())
    }
}
