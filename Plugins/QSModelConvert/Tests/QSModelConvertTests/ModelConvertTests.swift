import Foundation
import QSJSONParser
import QSModelConvert
import XCTest

final class ModelConvertTests: XCTestCase {
    /// System Funcs

    // MARK: - 转换

    func testDecodeFromDictionaryTextAndData() throws {
        let object: [String: Any] = ["eventName": "启动", "createdAt": 0, "extra": NSNull()]
        let text = #"{"eventName":"启动","createdAt":0,"extra":null}"#
        XCTAssertEqual(try ModelConvert.decode(type: TestEvent.self, fromJSONObject: object), event)
        XCTAssertEqual(try ModelConvert.decode(type: TestEvent.self, from: text), event)
        XCTAssertEqual(try ModelConvert.decode(type: TestEvent.self, from: Data(text.utf8)), event)
    }

    func testDictionaryAndArrayRoundTrips() throws {
        let dictionary = try ModelConvert.dictionary(from: event)
        XCTAssertEqual(dictionary["eventName"] as? String, event.eventName)
        XCTAssertEqual(dictionary["createdAt"] as? Int, 0)
        XCTAssertEqual(try ModelConvert.decode(type: TestEvent.self, fromJSONObject: dictionary), event)

        let array = try ModelConvert.array(from: [event, event])
        XCTAssertEqual(array.count, 2)
        XCTAssertEqual(try ModelConvert.decode(type: [TestEvent].self, fromJSONObject: array), [event, event])
        XCTAssertTrue(try ModelConvert.array(from: [TestEvent]()).isEmpty)
    }

    func testNestedUnicodeRoundTrip() throws {
        let nested = TestEvent(
            eventName: "点击🍎", createdAt: event.createdAt, extra: ["内容": "第一行\n\"引号\"\\路径"]
        )
        let payload = ["events": [event, nested]]
        let data = try ModelConvert.data(from: payload)
        let text = try ModelConvert.string(from: payload)
        XCTAssertEqual(try ModelConvert.decode(type: [String: [TestEvent]].self, from: data), payload)
        XCTAssertEqual(try ModelConvert.decode(type: [String: [TestEvent]].self, from: text), payload)
    }

    func testTextAndStringValueAreDistinct() throws {
        XCTAssertEqual(try ModelConvert.decode(type: Int.self, from: "123"), 123)
        XCTAssertEqual(try ModelConvert.decode(type: String.self, fromJSONObject: "123"), "123")
        XCTAssertEqual(try ModelConvert.decode(type: String.self, from: #""123""#), "123")
        XCTAssertEqual(try ModelConvert.string(from: "123"), #""123""#)
    }

    func testTopLevelNumbersBooleansAndNull() throws {
        XCTAssertEqual(try ModelConvert.decode(type: Double.self, fromJSONObject: -1.25), -1.25)
        XCTAssertTrue(try ModelConvert.decode(type: Bool.self, from: Data("true".utf8)))
        XCTAssertFalse(try ModelConvert.decode(type: Bool.self, fromJSONObject: false))
        XCTAssertNil(try ModelConvert.decode(type: Int?.self, fromJSONObject: NSNull()))
        XCTAssertNil(try ModelConvert.decode(type: Int?.self, from: "null"))
        XCTAssertEqual(try ModelConvert.data(from: false), Data("false".utf8))
        XCTAssertEqual(try ModelConvert.string(from: Int?.none), "null")
    }

    // MARK: - 自定义策略

    func testCustomStrategiesForAllConversions() throws {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601

        let text = try ModelConvert.string(from: event, encoder: encoder)
        XCTAssertEqual(text, #"{"created_at":"2001-01-01T00:00:00Z","event_name":"启动"}"#)
        XCTAssertEqual(try ModelConvert.decode(type: TestEvent.self, from: text, decoder: decoder), event)
        let data = try ModelConvert.data(from: event, encoder: encoder)
        XCTAssertEqual(data, Data(text.utf8))
        XCTAssertEqual(try ModelConvert.decode(type: TestEvent.self, from: data, decoder: decoder), event)

        let dictionary = try ModelConvert.dictionary(from: event, encoder: encoder)
        XCTAssertEqual(dictionary["created_at"] as? String, "2001-01-01T00:00:00Z")
        let array = try ModelConvert.array(from: [event], encoder: encoder)
        XCTAssertEqual(try ModelConvert.decode(type: [TestEvent].self, fromJSONObject: array, decoder: decoder), [event])
        XCTAssertThrowsError(try ModelConvert.decode(type: TestEvent.self, from: text))
        XCTAssertEqual(try ModelConvert.dictionary(from: event)["createdAt"] as? Int, 0)
    }

    // MARK: - 错误传递

    func testInvalidTextPreservesDecodingError() {
        for text in ["", "{", "未加引号"] {
            XCTAssertThrowsError(try ModelConvert.decode(type: TestEvent.self, from: text)) { error in
                guard case DecodingError.dataCorrupted = error else {
                    return XCTFail("期望 dataCorrupted，实际为 \(error)")
                }
            }
        }
    }

    func testMissingKeyPreservesFieldName() {
        XCTAssertThrowsError(try ModelConvert.decode(type: TestEvent.self, fromJSONObject: ["createdAt": 0])) { error in
            guard case DecodingError.keyNotFound(let key, _) = error else {
                return XCTFail("期望 keyNotFound，实际为 \(error)")
            }
            XCTAssertEqual(key.stringValue, "eventName")
        }
    }

    func testTypeMismatchPreservesCodingPath() {
        let text = #"[{"eventName":42,"createdAt":0}]"#
        XCTAssertThrowsError(try ModelConvert.decode(type: [TestEvent].self, from: text)) { error in
            guard case DecodingError.typeMismatch(let type, let context) = error else {
                return XCTFail("期望 typeMismatch，实际为 \(error)")
            }
            XCTAssertTrue(type == String.self)
            XCTAssertEqual(context.codingPath.first?.intValue, 0)
            XCTAssertEqual(context.codingPath.last?.stringValue, "eventName")
        }
    }

    func testInvalidJSONObjectPreservesParserError() {
        let invalid: [Any] = [Date(), [1: "key"], Double.nan, ["nested": [Double.infinity]]]
        for object in invalid {
            XCTAssertThrowsError(try ModelConvert.decode(type: TestEvent.self, fromJSONObject: object)) { error in
                guard case JSONParserError.invalidJSONObject = error else {
                    return XCTFail("期望 invalidJSONObject，实际为 \(error)")
                }
            }
        }
    }

    func testInvalidNumberPreservesEncodingError() {
        XCTAssertThrowsError(try ModelConvert.dictionary(from: ["value": Double.nan])) { error in
            guard case EncodingError.invalidValue(_, let context) = error else {
                return XCTFail("期望 invalidValue，实际为 \(error)")
            }
            XCTAssertEqual(context.codingPath.last?.stringValue, "value")
        }
    }

    func testWrongContainerPreservesParserTypeMismatch() {
        XCTAssertThrowsError(try ModelConvert.dictionary(from: [event])) { error in
            guard case JSONParserError.typeMismatch(let expected, let actual) = error else {
                return XCTFail("期望 typeMismatch，实际为 \(error)")
            }
            XCTAssertTrue(expected == [String: Any].self)
            XCTAssertTrue(actual == [Any].self)
        }
        XCTAssertThrowsError(try ModelConvert.array(from: event)) { error in
            guard case JSONParserError.typeMismatch(let expected, let actual) = error else {
                return XCTFail("期望 typeMismatch，实际为 \(error)")
            }
            XCTAssertTrue(expected == [Any].self)
            XCTAssertTrue(actual == [String: Any].self)
        }
    }

    /// Properties

    private let event = TestEvent(eventName: "启动", createdAt: Date(timeIntervalSinceReferenceDate: 0), extra: nil)
}
