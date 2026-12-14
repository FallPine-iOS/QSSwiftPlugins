import XCTest
@testable import QSDeviceInfo

final class QSDeviceIdentifierTests: XCTestCase {
    /// Custom Funcs

    func testSameVendorProducesDistinctAppIdentifiers() async {
        let first = QSDeviceIdentifier(bundleId: "com.example.one", storage: MemoryDeviceStorage())
        let second = QSDeviceIdentifier(bundleId: "com.example.two", storage: MemoryDeviceStorage())
        let a = await first.getUserId { Self.vendorId }
        let b = await second.getUserId { Self.vendorId }
        XCTAssertEqual(a, Self.digest)
        XCTAssertNotNil(b)
        XCTAssertNotEqual(a, b)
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
        XCTAssertEqual(saved.count, 64)
        XCTAssertTrue(saved.allSatisfy { "0123456789abcdef".contains($0) })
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
        XCTAssertEqual(retried, Self.digest)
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
        XCTAssertEqual(retried, Self.digest)
        XCTAssertEqual(writes, 2)
    }

    func testDuplicateInsertReturnsPersistedValue() async {
        let storage = MemoryDeviceStorage()
        await storage.simulateConcurrentInsert(value: Self.digest)
        let identifier = QSDeviceIdentifier(bundleId: "com.example.one", storage: storage)
        let value = await identifier.getUserId { nil }
        XCTAssertEqual(value, Self.digest)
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
}
