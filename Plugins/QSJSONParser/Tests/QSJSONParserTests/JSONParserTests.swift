import Foundation
import QSJSONParser
import XCTest

final class JSONParserTests: XCTestCase {
    /// Custom Funcs

    // MARK: - 解析

    func testDictionaryAndArrayFromStringAndData() throws {
        let dictionary = #"{"id":7,"items":[1,2]}"#
        let array = #"[{"id":7},null]"#

        XCTAssertEqual(try JSONParser.dictionary(from: dictionary)["id"] as? Int, 7)
        XCTAssertEqual(try JSONParser.dictionary(from: Data(dictionary.utf8))["items"] as? [Int], [1, 2])
        XCTAssertTrue(try JSONParser.array(from: array).last is NSNull)
        let items = try JSONParser.array(from: Data(array.utf8))
        XCTAssertEqual((items.first as? [String: Int])?["id"], 7)
    }

    func testTopLevelFragments() throws {
        XCTAssertEqual(try JSONParser.object(from: #""Hello""#) as? String, "Hello")
        XCTAssertEqual(try JSONParser.object(from: Data("123".utf8)) as? Int, 123)
        XCTAssertEqual(try JSONParser.object(from: "-0.5") as? Double, -0.5)
        XCTAssertEqual(try JSONParser.object(from: "true") as? Bool, true)
        XCTAssertTrue(try JSONParser.object(from: "null") is NSNull)
    }

    func testInvalidInputPreservesDecodingError() {
        for data in [Data(), Data("{".utf8), Data("hello".utf8), Data([0xFF])] {
            XCTAssertFalse(JSONParser.isValidJSON(data: data))
            XCTAssertThrowsError(try JSONParser.object(from: data)) { error in
                guard case JSONParserError.decodingFailed(let underlying) = error else {
                    return XCTFail("期望 decodingFailed，实际为 \(error)")
                }
                XCTAssertFalse(underlying.localizedDescription.isEmpty)
            }
        }
    }

    func testTypeMismatchIsDistinctFromInvalidJSON() {
        XCTAssertThrowsError(try JSONParser.dictionary(from: "[]")) { error in
            guard case JSONParserError.typeMismatch(let expected, let actual) = error else {
                return XCTFail("期望 typeMismatch，实际为 \(error)")
            }
            XCTAssertTrue(expected == [String: Any].self)
            XCTAssertTrue(actual == [Any].self)
        }
    }

    func testTypeMismatchReportsPublicTypes() {
        let cases: [(String, Any.Type)] = [
            ("{}", [String: Any].self), (#""Hello""#, String.self), ("true", Bool.self),
            ("1", NSNumber.self), ("null", NSNull.self)
        ]
        for (input, type) in cases {
            XCTAssertThrowsError(try JSONParser.array(from: Data(input.utf8))) { error in
                guard case JSONParserError.typeMismatch(let expected, let actual) = error else {
                    return XCTFail("期望 typeMismatch，实际为 \(error)")
                }
                XCTAssertTrue(expected == [Any].self)
                XCTAssertTrue(actual == type, "输入 \(input) 的类型应为 \(type)")
                XCTAssertTrue(error.localizedDescription.contains(String(describing: type)))
            }
        }
    }

    func testReadingOptionsReplaceDefaults() throws {
        XCTAssertTrue(JSONParser.isValidJSON(string: "123"))
        XCTAssertFalse(JSONParser.isValidJSON(string: "123", options: []))
        XCTAssertThrowsError(try JSONParser.object(from: "123", options: [.mutableContainers]))
        let value = try JSONParser.object(from: "123", options: [.mutableContainers, .fragmentsAllowed])
        XCTAssertEqual(value as? Int, 123)
        XCTAssertTrue(try JSONParser.object(from: "[]", options: [.mutableContainers]) is NSMutableArray)
    }

    func testJSON5IsOptIn() throws {
        let string = "{'count': 3}"
        let data = Data("['text']".utf8)
        XCTAssertFalse(JSONParser.isValidJSON(string: string))
        XCTAssertTrue(JSONParser.isValidJSON(string: string, options: [.json5Allowed]))
        XCTAssertFalse(JSONParser.isValidJSON(data: data))
        XCTAssertTrue(JSONParser.isValidJSON(data: data, options: [.json5Allowed]))
        XCTAssertEqual(try JSONParser.dictionary(from: string, options: [.json5Allowed])["count"] as? Int, 3)
        XCTAssertEqual(try JSONParser.array(from: data, options: [.json5Allowed]) as? [String], ["text"])
    }

    // MARK: - 序列化与校验

    func testFragmentSerialization() throws {
        XCTAssertEqual(try JSONParser.string(from: "Hello"), #""Hello""#)
        XCTAssertEqual(try JSONParser.string(from: 123), "123")
        XCTAssertEqual(try JSONParser.data(from: false), Data("false".utf8))
        XCTAssertEqual(try JSONParser.string(from: NSNull()), "null")
    }

    func testWritingOptionsReplaceDefaults() throws {
        XCTAssertFalse(JSONParser.isValidJSONObject(object: 42, options: []))
        XCTAssertThrowsError(try JSONParser.data(from: 42, options: [.prettyPrinted]))
        XCTAssertEqual(try JSONParser.string(from: 42, options: [.sortedKeys, .fragmentsAllowed]), "42")
        XCTAssertEqual(try JSONParser.string(from: [1, 2], options: []), "[1,2]")
    }

    func testOutputFormatting() throws {
        XCTAssertEqual(try JSONParser.string(from: ["values": [1, 2]]), #"{"values":[1,2]}"#)
        let object = ["b": "x/y", "a": "ok"]
        let sorted = try JSONParser.string(from: object, options: [.sortedKeys, .withoutEscapingSlashes])
        XCTAssertEqual(sorted, #"{"a":"ok","b":"x/y"}"#)
        let pretty = try JSONParser.data(from: object, options: [.prettyPrinted])
        XCTAssertTrue(pretty.contains(0x0A))
        XCTAssertEqual(try JSONParser.dictionary(from: pretty) as? [String: String], object)
    }

    func testJSONTextAndSwiftStringAreDifferent() {
        XCTAssertFalse(JSONParser.isValidJSON(string: "Hello"))
        XCTAssertTrue(JSONParser.isValidJSON(string: #""Hello""#))
        XCTAssertTrue(JSONParser.isValidJSONObject(object: "Hello"))
        XCTAssertFalse(JSONParser.isValidJSONObject(object: "Hello", options: []))
    }

    func testInvalidObjectsAreRejectedBeforeWriting() {
        let invalid: [Any] = [
            Date(), [1: "key"], ["date": Date()], Double.nan, Double.infinity,
            -Double.infinity, NSDecimalNumber.notANumber, [Double.nan], ["values": [Double.infinity]]
        ]
        for object in invalid {
            XCTAssertFalse(JSONParser.isValidJSONObject(object: object))
            XCTAssertThrowsError(try JSONParser.string(from: object)) { error in
                guard case JSONParserError.invalidJSONObject = error else {
                    return XCTFail("期望 invalidJSONObject，实际为 \(error)")
                }
            }
        }
    }

    func testNestedUnicodeRoundTrip() throws {
        let text = "中文🍎\n\"引号\"\\路径"
        let object: [String: Any] = ["items": [["text": text, "value": NSNull()]], "enabled": true]
        let data = try JSONParser.data(from: object)
        let decoded = try JSONParser.dictionary(from: data)
        XCTAssertEqual(decoded as NSDictionary, object as NSDictionary)
    }
}
