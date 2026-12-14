import Foundation
@testable import QSSharedPreferences
import XCTest

final class QSPreferencesStorageTests: XCTestCase {
    /// Custom Funcs

    func testInvalidKeysSkipWritesAndEncoding() async throws {
        let prefs = try makePreferences()
        for key in ["", " ", "\t\n", "　"] {
            prefs.setInt(key: key, value: 5)
            try await prefs.setObject(key: key, value: Double.nan)
            XCTAssertNil(prefs.getInt(key: key))
            let result = try await prefs.getObject(key: key, type: Double.self)
            XCTAssertNil(result)
            XCTAssertFalse(prefs.contains(key: key))
            prefs.remove(key: key)
        }
        XCTAssertTrue(prefs.getAllKeys().isEmpty)
    }

    func testOriginalKeyPreservedAndPrefixRemovedOnce() throws {
        let prefs = try makePreferences()
        let keys = [" name ", "name", "QSSharedPreferences.name", "用户.名称", "🌲", "\u{301}key"]
        for key in keys {
            prefs.setString(key: key, value: key)
        }
        XCTAssertEqual(Set(prefs.getAllKeys()), Set(keys))
        for key in keys {
            XCTAssertEqual(prefs.getString(key: key), key)
        }
        prefs.removeAll()
        for key in keys {
            XCTAssertFalse(prefs.contains(key: key))
        }
    }

    func testRemoveAllOnlyAffectsPluginKeysInCurrentSuite() throws {
        let defaults = try makeDefaults()
        let prefs = QSSharedPreferences(storage: QSPreferencesStorage(defaults: defaults))
        let other = try makePreferences()
        let key = UUID().uuidString
        defer { QSSharedPreferences.remove(key: key) }
        QSSharedPreferences.setInt(key: key, value: 10)
        other.setInt(key: key, value: 20)
        XCTAssertFalse(prefs.contains(key: key))
        prefs.setInt(key: key, value: 30)
        prefs.setBool(key: "enabled", value: false)
        defaults.set("host", forKey: key)
        defaults.set("other", forKey: "Other.QSSharedPreferences.name")
        XCTAssertEqual(Set(prefs.getAllKeys()), [key, "enabled"])

        prefs.removeAll()
        prefs.removeAll()
        XCTAssertTrue(prefs.getAllKeys().isEmpty)
        XCTAssertNil(defaults.object(forKey: "QSSharedPreferences." + key))
        XCTAssertEqual(defaults.string(forKey: key), "host")
        XCTAssertEqual(defaults.string(forKey: "Other.QSSharedPreferences.name"), "other")
        XCTAssertEqual(other.getInt(key: key), 20)
        XCTAssertEqual(QSSharedPreferences.getInt(key: key), 10)
    }

    func testInstancesInSameSuite() async throws {
        let defaults = try makeDefaults()
        let first = QSSharedPreferences(storage: QSPreferencesStorage(defaults: defaults))
        let second = QSSharedPreferences(storage: QSPreferencesStorage(defaults: defaults))
        try await first.setObject(key: "scores", value: [1, 2, 3])
        let scores = try await second.getObject(key: "scores", type: [Int].self)
        XCTAssertEqual(scores, [1, 2, 3])
        second.remove(key: "scores")
        XCTAssertFalse(first.contains(key: "scores"))
    }

    func testConcurrentWritesAndReads() async throws {
        let prefs = try makePreferences()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<32 {
                group.addTask {
                    let key = String(index)
                    prefs.setInt(key: key, value: index)
                    XCTAssertEqual(prefs.getInt(key: key), index)
                    try await prefs.setObject(key: key, value: [index])
                    let result = try await prefs.getObject(key: key, type: [Int].self)
                    XCTAssertEqual(result, [index])
                }
            }
            try await group.waitForAll()
        }
        XCTAssertEqual(prefs.getAllKeys().count, 32)
    }

    private func makePreferences() throws -> QSSharedPreferences {
        try QSSharedPreferences(storage: QSPreferencesStorage(defaults: makeDefaults()))
    }

    private func makeDefaults() throws -> UserDefaults {
        let suite = "QSPreferencesStorageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock {
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        return defaults
    }
}
