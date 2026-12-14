import Foundation
import QSSharedPreferences
import XCTest

final class QSPreferencesModelTests: XCTestCase {
    private struct User: Codable, Sendable, Equatable {
        let name: String
        let age: Int
    }

    /// System Funcs

    override func tearDown() {
        QSSharedPreferences.remove(key: key)
        super.tearDown()
    }

    /// Custom Funcs

    func testObjectUsesJSONData() async throws {
        let user = User(name: "小林", age: 28)
        try await QSSharedPreferences.setObject(key: key, value: user)
        let data = try XCTUnwrap(QSSharedPreferences.getData(key: key))
        XCTAssertEqual(try JSONDecoder().decode(User.self, from: data), user)
        let result = try await QSSharedPreferences.getObject(key: key, type: User.self)
        XCTAssertEqual(result, user)
    }

    func testArraysIncludingEmptyArray() async throws {
        for users in [[], [User(name: "Song", age: 25), User(name: "Tom", age: 28)]] {
            try await QSSharedPreferences.setObject(key: key, value: users)
            let result = try await QSSharedPreferences.getObject(key: key, type: [User].self)
            XCTAssertEqual(result, users)
        }
    }

    func testMissingAndNonDataValues() async throws {
        let missing = try await QSSharedPreferences.getObject(key: key, type: User.self)
        XCTAssertNil(missing)
        QSSharedPreferences.setString(key: key, value: "text")
        let differentType = try await QSSharedPreferences.getObject(key: key, type: User.self)
        XCTAssertNil(differentType)
    }

    func testFailedEncodingPreservesOriginalValue() async throws {
        QSSharedPreferences.setString(key: key, value: "old")
        do {
            try await QSSharedPreferences.setObject(key: key, value: [Double.nan])
            XCTFail("预期 JSON 编码失败")
        } catch QSSharedPreferencesError.encodingFailed(let error) {
            XCTAssertTrue(error is EncodingError)
        }
        XCTAssertEqual(QSSharedPreferences.getString(key: key), "old")
    }

    func testInvalidJSONAndIncompatibleSchema() async throws {
        for data in [Data(), Data("{}".utf8)] {
            QSSharedPreferences.setData(key: key, value: data)
            do {
                _ = try await QSSharedPreferences.getObject(key: key, type: User.self)
                XCTFail("预期 JSON 解码失败")
            } catch QSSharedPreferencesError.decodingFailed(let error) {
                XCTAssertTrue(error is DecodingError)
            }
        }
    }

    /// Properties

    private let key = "ModelTests.\(UUID().uuidString)"
}
