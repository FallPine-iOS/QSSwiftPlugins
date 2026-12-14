import Foundation
import QSSharedPreferences
import XCTest

final class QSSharedPreferencesTests: XCTestCase {
    /// System Funcs

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: "QSSharedPreferences." + key)
        super.tearDown()
    }

    /// Custom Funcs

    func testMissingKey() {
        XCTAssertFalse(QSSharedPreferences.contains(key: key))
        XCTAssertNil(QSSharedPreferences.getBool(key: key))
        XCTAssertNil(QSSharedPreferences.getInt(key: key))
        XCTAssertNil(QSSharedPreferences.getDouble(key: key))
        XCTAssertNil(QSSharedPreferences.getString(key: key))
        XCTAssertNil(QSSharedPreferences.getStringList(key: key))
        XCTAssertNil(QSSharedPreferences.getData(key: key))
        XCTAssertNil(QSSharedPreferences.getDate(key: key))
    }

    func testBoolDoesNotBridgeToNumbers() {
        for value in [true, false] {
            QSSharedPreferences.setBool(key: key, value: value)
            XCTAssertEqual(QSSharedPreferences.getBool(key: key), value)
            XCTAssertNil(QSSharedPreferences.getInt(key: key))
            XCTAssertNil(QSSharedPreferences.getDouble(key: key))
        }
    }

    func testIntLimitsAndType() {
        for value in [Int.min, -1, 0, 1, Int.max] {
            QSSharedPreferences.setInt(key: key, value: value)
            XCTAssertEqual(QSSharedPreferences.getInt(key: key), value)
            XCTAssertNil(QSSharedPreferences.getBool(key: key))
            XCTAssertNil(QSSharedPreferences.getDouble(key: key))
            XCTAssertNil(QSSharedPreferences.getString(key: key))
        }
    }

    func testDoubleDoesNotBridgeToIntegers() {
        for value in [0.0, 1.0, -1.25, Double.pi] {
            QSSharedPreferences.setDouble(key: key, value: value)
            XCTAssertEqual(QSSharedPreferences.getDouble(key: key), value)
            XCTAssertNil(QSSharedPreferences.getBool(key: key))
            XCTAssertNil(QSSharedPreferences.getInt(key: key))
        }
    }

    func testStringAndList() {
        for value in ["", "  ", "1", " 偏好设置 🌲\n"] {
            QSSharedPreferences.setString(key: key, value: value)
            XCTAssertEqual(QSSharedPreferences.getString(key: key), value)
            XCTAssertNil(QSSharedPreferences.getInt(key: key))
            XCTAssertNil(QSSharedPreferences.getStringList(key: key))
        }

        for value in [[], ["中文", "", "Swift", "中文"]] {
            QSSharedPreferences.setStringList(key: key, value: value)
            XCTAssertEqual(QSSharedPreferences.getStringList(key: key), value)
            XCTAssertNil(QSSharedPreferences.getString(key: key))
        }
    }

    func testDataAndDate() {
        for value in [Data(), Data([0, 128, 255])] {
            QSSharedPreferences.setData(key: key, value: value)
            XCTAssertEqual(QSSharedPreferences.getData(key: key), value)
            XCTAssertNil(QSSharedPreferences.getDate(key: key))
        }

        let date = Date(timeIntervalSince1970: 1_700_000_000.125)
        QSSharedPreferences.setDate(key: key, value: date)
        XCTAssertEqual(QSSharedPreferences.getDate(key: key), date)
        XCTAssertNil(QSSharedPreferences.getData(key: key))
    }

    func testPrefixOverwriteAndRemoval() {
        QSSharedPreferences.setString(key: key, value: "old")
        XCTAssertEqual(UserDefaults.standard.string(forKey: "QSSharedPreferences." + key), "old")
        XCTAssertNil(UserDefaults.standard.object(forKey: key))
        XCTAssertTrue(QSSharedPreferences.getAllKeys().contains(key))

        QSSharedPreferences.setInt(key: key, value: 42)
        XCTAssertTrue(QSSharedPreferences.contains(key: key))
        XCTAssertNil(QSSharedPreferences.getString(key: key))
        XCTAssertEqual(QSSharedPreferences.getInt(key: key), 42)

        QSSharedPreferences.remove(key: key)
        XCTAssertNil(UserDefaults.standard.object(forKey: "QSSharedPreferences." + key))
        QSSharedPreferences.remove(key: key)
        XCTAssertFalse(QSSharedPreferences.contains(key: key))
    }

    func testInvalidGroups() {
        for group in ["", "  ", "group", "group.", "group..test", "group.a/b", " group.demo", "demo.app"] {
            XCTAssertThrowsError(try QSSharedPreferences.shared(appGroup: group)) { error in
                guard case QSSharedPreferencesError.invalidAppGroup = error else {
                    return XCTFail("预期返回 invalidAppGroup，实际为 \(error)")
                }
            }
        }
    }

    func testUnavailableGroupDoesNotFallBackToStandard() throws {
        let identifier = "group.com.example.tests.\(UUID().uuidString)"
        do {
            _ = try QSSharedPreferences.shared(appGroup: identifier)
            XCTFail("未授权的随机 App Group 不应创建可用的共享实例")
        } catch QSSharedPreferencesError.appGroupUnavailable {
            // 通过格式校验后，系统拒绝访问未配置的容器。
        }
    }

    /// Properties

    private let key = "Tests.\(UUID().uuidString)"
}
