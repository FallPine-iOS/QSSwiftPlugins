import XCTest
@testable import QSDeviceInfo

final class QSDeviceIdentifierTests: XCTestCase {
    /// Custom Funcs

    func testSameVendorProducesDistinctAppIdentifiers() async {
        let first = QSDeviceIdentifier(bundleId: "com.example.one", storage: MemoryDeviceStorage())
        let second = QSDeviceIdentifier(bundleId: "com.example.two", storage: MemoryDeviceStorage())
        let a = await first.getUserId { Self.vendorId }
        let b = await second.getUserId { Self.vendorId }
        XCTAssertEqual(a, Self.appUUID)
        XCTAssertNotNil(b)
        XCTAssertNotEqual(a, b)
    }

    func testSameAppDistinguishesDevices() async throws {
        let first = QSDeviceIdentifier(bundleId: "com.example.one", storage: MemoryDeviceStorage())
        let second = QSDeviceIdentifier(bundleId: "com.example.one", storage: MemoryDeviceStorage())
        let a = await first.getUserId { Self.vendorId }
        let b = await second.getUserId { "01234567-89AB-CDEF-0123-456789ABCDE0" }
        XCTAssertNotEqual(try XCTUnwrap(a), try XCTUnwrap(b))
    }

    func testSameAppAndIDFVRegenerateSameUUIDWithoutStoredRecord() async {
        let first = QSDeviceIdentifier(bundleId: "com.example.one", storage: MemoryDeviceStorage())
        let fresh = QSDeviceIdentifier(bundleId: "com.example.one", storage: MemoryDeviceStorage())
        let original = await first.getUserId { Self.vendorId }
        let regenerated = await fresh.getUserId { Self.vendorId }
        XCTAssertEqual(original, Self.appUUID)
        XCTAssertEqual(regenerated, original)
    }

    func testConcurrentFallbackIsSavedOnceAndSurvivesIDFVRecovery() async throws {
        let storage = MemoryDeviceStorage()
        let identifier = QSDeviceIdentifier(bundleId: "com.example.one", storage: storage)
        let results = await withTaskGroup(of: String?.self) { group in
            for _ in 0..<50 {
                group.addTask { await identifier.getUserId { nil } }
            }
            var values = Set<String?>()
            for await value in group { values.insert(value) }
            return values
        }
        XCTAssertEqual(results.count, 1)
        let saved = try XCTUnwrap(results.first ?? nil)
        XCTAssertNotNil(UUID(uuidString: saved))
        let cached = await identifier.getUserId { XCTFail("命中内存后不应获取 IDFV"); return nil }
        XCTAssertEqual(cached, saved)
        let reads = await storage.reads
        let writes = await storage.writes
        XCTAssertEqual(reads, 1)
        XCTAssertEqual(writes, 1)

        let relaunched = QSDeviceIdentifier(bundleId: "com.example.one", storage: storage)
        let restored = await relaunched.getUserId { Self.vendorId }
        XCTAssertEqual(restored, saved)
    }

    func testReadErrorDoesNotOverwriteExistingValueAndAllowsRetry() async {
        let storage = MemoryDeviceStorage(value: Self.digest)
        await storage.failNextRead()
        let identifier = QSDeviceIdentifier(bundleId: "com.example.one", storage: storage)
        let failed = await identifier.getUserId { XCTFail("读取失败不应生成新标识"); return nil }
        let retried = await identifier.getUserId { nil }
        let writes = await storage.writes
        XCTAssertNil(failed)
        XCTAssertEqual(retried, Self.appUUID)
        XCTAssertEqual(writes, 0)
    }

    func testWriteErrorDoesNotCacheTemporaryValue() async {
        let storage = MemoryDeviceStorage()
        await storage.failNextWrite()
        let identifier = QSDeviceIdentifier(bundleId: "com.example.one", storage: storage)
        let failed = await identifier.getUserId { nil }
        let retried = await identifier.getUserId { Self.vendorId }
        let writes = await storage.writes
        XCTAssertNil(failed)
        XCTAssertEqual(retried, Self.appUUID)
        XCTAssertEqual(writes, 2)
    }

    func testDuplicateInsertReturnsPersistedValue() async {
        let storage = MemoryDeviceStorage()
        await storage.simulateConcurrentInsert(value: Self.digest)
        let identifier = QSDeviceIdentifier(bundleId: "com.example.one", storage: storage)
        let value = await identifier.getUserId { nil }
        XCTAssertEqual(value, Self.appUUID)
    }

    func testExistingDigestReturnsStableUUIDWithoutRewritingKeychain() async throws {
        // RFC 9562 附录 B.2 的 SHA-256 和 UUIDv8 示例。
        let digest = "5c146b143c524afd938a375d0df1fbf6fe12a66b645f72f6158759387e51f3c8"
        let storage = MemoryDeviceStorage(value: digest)
        for _ in 0..<2 {
            let identifier = QSDeviceIdentifier(bundleId: "com.example.one", storage: storage)
            let value = await identifier.getUserId { XCTFail("已存储哈希时不应获取 IDFV"); return nil }
            XCTAssertEqual(value, "5C146B14-3C52-8AFD-938A-375D0DF1FBF6")
        }
        let saved = try await storage.read()
        let writes = await storage.writes
        XCTAssertEqual(saved, digest)
        XCTAssertEqual(writes, 0)
    }

    func testInvalidRecordIsNeitherReturnedNorReplaced() async {
        for invalid in ["", Self.vendorId, Self.digest.uppercased(), String(repeating: "g", count: 64)] {
            let storage = MemoryDeviceStorage(value: invalid)
            let identifier = QSDeviceIdentifier(bundleId: "com.example.one", storage: storage)
            let value = await identifier.getUserId { Self.vendorId }
            let writes = await storage.writes
            XCTAssertNil(value)
            XCTAssertEqual(writes, 0)
        }
    }

    func testMissingBundleIdSkipsStorage() async {
        let storage = MemoryDeviceStorage()
        let identifier = QSDeviceIdentifier(bundleId: "", storage: storage)
        let value = await identifier.getUserId { Self.vendorId }
        let reads = await storage.reads
        XCTAssertNil(value)
        XCTAssertEqual(reads, 0)
    }

    /// Properties

    private static let vendorId = "01234567-89AB-CDEF-0123-456789ABCDEF"
    private static let digest = "455b9e5576e07883663e4dd9c69a44f57358f50bb896381847032d5714dccddd"
    private static let appUUID = "455B9E55-76E0-8883-A63E-4DD9C69A44F5"
}
