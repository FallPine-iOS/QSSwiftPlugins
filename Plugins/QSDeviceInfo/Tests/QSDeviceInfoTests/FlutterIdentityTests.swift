import XCTest
@testable import QSDeviceInfo

final class FlutterIdentityTests: XCTestCase {
    func testLegacyValueWinsWithoutWritesAndLateConfigurationIsRejected() async {
        let id = "affeBEEF-1234-4321-BA98-0123456789ab"
        let old = MemoryDeviceStorage(value: id)
        let current = MemoryDeviceStorage(value: String(repeating: "a", count: 64))
        let sut = QSDeviceIdentifier(bundleId: "test", storage: current)
        let ok = await sut.enableFlutterCompatibility(storage: old, requireExisting: true)
        XCTAssertTrue(ok)
        await old.failNextRead()
        let failed = await sut.getUserId { nil }
        XCTAssertNil(failed)
        let restored = await sut.getUserId { nil }
        XCTAssertEqual(restored, id)
        let late = await sut.enableFlutterCompatibility(storage: current, requireExisting: false)
        XCTAssertFalse(late)
        let writes = await current.writes
        let reads = await current.reads
        let legacyWrites = await old.writes
        XCTAssertEqual([writes, reads, legacyWrites], [0, 0, 0])
    }

    func testMissingOrCorruptIdentityIsNotReplaced() async {
        for value in [nil, "", "invalid"] as [String?] {
            let current = MemoryDeviceStorage()
            let sut = QSDeviceIdentifier(bundleId: "test", storage: current)
            _ = await sut.enableFlutterCompatibility(storage: MemoryDeviceStorage(value: value), requireExisting: value == nil)
            let result = await sut.getUserId { nil }
            let writes = await current.writes
            XCTAssertNil(result)
            XCTAssertEqual(writes, 0)
        }
    }

    func testConfirmedNewInstallUsesNativeIdentifier() async throws {
        let sut = QSDeviceIdentifier(bundleId: "test", storage: MemoryDeviceStorage())
        _ = await sut.enableFlutterCompatibility(storage: MemoryDeviceStorage(), requireExisting: false)
        let id = await sut.getUserId { nil }
        XCTAssertNotNil(UUID(uuidString: try XCTUnwrap(id)))
    }
}
