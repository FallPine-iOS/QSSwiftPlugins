import XCTest
@testable import QSIpLocation

final class QSIpLocationCacheTests: XCTestCase {
    /// System Funcs

    override func setUpWithError() throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        cache = QSIpLocationCache(defaults: defaults)
    }

    override func tearDown() {
        defaults?.removePersistentDomain(forName: suite)
    }

    /// Custom Funcs

    func testValidThroughExactly24Hours() {
        defaults.set(#"{"ip":"8.8.8.8"}"#, forKey: modelKey)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let time: Int64 = 1_800_000_000_000
        defaults.set(time - 86_400_000, forKey: timeKey)
        XCTAssertEqual(cache.read(now: now)?.ip, "8.8.8.8")
        for invalid in [time - 86_400_001, time + 1, time / 1000, 0, Int64.min, Int64.max] {
            defaults.set(invalid, forKey: timeKey)
            XCTAssertNil(cache.read(now: now))
        }
    }

    func testReadNormalizesOldCountryFieldsWithoutExtendingExpiry() {
        let time: Int64 = 1_800_000_000_000
        defaults.set(time, forKey: timeKey)
        defaults.set(#"{"ip":"192.0.2.1","countryName":"US","countryCode":"US"}"#, forKey: modelKey)
        let now = Date(timeIntervalSince1970: 1_800_000_100)
        let oldCode = cache.read(now: now)
        XCTAssertEqual(oldCode?.countryName, "United States")
        XCTAssertEqual(oldCode?.countryCode, "US")
        defaults.set(#"{"ip":"192.0.2.1","countryName":"United States","countryCode":"United States"}"#, forKey: modelKey)
        let oldName = cache.read(now: now)
        XCTAssertEqual(oldName?.countryName, "United States")
        XCTAssertNil(oldName?.countryCode)
        XCTAssertEqual(defaults.object(forKey: timeKey) as? Int64, time)
        XCTAssertNil(cache.read(now: now.addingTimeInterval(86400)))
    }

    func testMissingInvalidOrPartialCache() {
        defaults.set(#"{"ip":"8.8.8.8"}"#, forKey: modelKey)
        XCTAssertNil(cache.read())
        defaults.set("invalid", forKey: timeKey)
        XCTAssertNil(cache.read())
        defaults.set(Int64(Date().timeIntervalSince1970 * 1000), forKey: timeKey)
        for invalid in ["{", "[]", "{}", #"{"ip":"bad"}"#, #"{"ip":"fe80::1%en0"}"#] {
            defaults.set(invalid, forKey: modelKey)
            XCTAssertNil(cache.read())
        }
        defaults.removeObject(forKey: modelKey)
        XCTAssertNil(cache.read())
    }

    func testWriteAndLegacyCleanupLeaveOtherKeysAlone() {
        let legacy = [
            "ipLoactionModelKey", "ipLoactionModelLoadTimeKey", "kPublicIpKey", "kPublicIpLoadTimeKey",
            "kIpLocationModelKey", "kIpLocationModelLoadTimeKey", "kIpLoacationKey", "kIpLoacationLoadTimeKey"
        ]
        for key in legacy { defaults.set("old", forKey: key) }
        defaults.set("other", forKey: "flutter.kPublicIpKey")
        cache.write(model: QSIpLocationModel(ip: "2001:db8::1", timezone: "UTC"))
        cache.clearLegacyKeys()
        for key in legacy { XCTAssertNil(defaults.object(forKey: key)) }
        XCTAssertEqual(defaults.string(forKey: "flutter.kPublicIpKey"), "other")
        XCTAssertEqual(cache.read()?.ip, "2001:db8::1")
        XCTAssertEqual(cache.read()?.timezone, "UTC")
        XCTAssertGreaterThan(defaults.double(forKey: timeKey), 1_000_000_000_000)
    }

    /// Properties

    private let suite = "QSIpLocationTests." + UUID().uuidString
    private let modelKey = "kQSIpLocationModelKey"
    private let timeKey = "kQSIpLocationModelLoadTimeKey"
    private var defaults: UserDefaults!
    private var cache: QSIpLocationCache!
}
