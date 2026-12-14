import XCTest
@testable import QSEventAnalytics

final class EventTests: XCTestCase {
    func testAllEventTypes() {
        let types = QSApiEventType.allCases
        XCTAssertEqual(types.map(\.typeCode), ["in", "out", "in", "out", "click", "click", "load", "in", "out", "load", "error"])
        XCTAssertEqual(types.map { $0.eventName(name: "A") }, [
            "A", "A", "进入-【A】", "离开-【A】", "点击-A", "值改变-A", "加载-A",
            "显示-【A】", "关闭-【A】", "状态-A", "错误-A"
        ])
    }

    func testParameterAndURLValidation() throws {
        try ExampleEvent.names().validate()
        XCTAssertThrowsError(try ExampleEvent.names(first: " ").validate())
        XCTAssertThrowsError(try ExampleEvent.names(first: " uid ").validate())
        for url in ["", "ftp://example.com", "relative/path", "https://"] {
            XCTAssertThrowsError(try QSApiConfig(api: url, parameterNameModel: ExampleEvent.names()).validate())
        }
        XCTAssertFalse(ExampleEvent.model(code: " ").isValid)
        XCTAssertFalse(ExampleEvent.model(type: nil).isValid)
        XCTAssertFalse(ExampleEvent.model(extra: ["x": .double(.nan)]).isValid)
    }

    func testMappedFieldsAndMissingLocation() throws {
        let body = try ApiEventRequest.makeBody(record: ExampleEvent.record(), userId: "uid-1", ip: "", country: "", city: "")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json.count, 14)
        XCTAssertEqual(json["sid"] as? String, "original")
        XCTAssertEqual(json["uid"] as? String, "uid-1")
        XCTAssertEqual(json["ts"] as? Int, 1234)
        XCTAssertEqual(json["name"] as? String, "点击-首页")
        XCTAssertEqual(json["environment"] as? String, "dev")
        XCTAssertTrue(json["content"] is NSNull)
        for field in ["ip", "country", "city", "page"] { XCTAssertEqual(json[field] as? String, "") }
        XCTAssertNil(json["eventId"])
    }

    func testTypedExtraSurvivesStorageAndUpload() throws {
        let extra: [String: QSEventValue] = ["name": "year", "count": 3, "price": 29.99, "zero": .double(0)]
        let data = try JSONEncoder().encode(ExampleEvent.record(extra: extra))
        let record = try JSONDecoder().decode(StoredEvent.self, from: data)
        XCTAssertEqual(record.event.extra, extra)
        let body = try ApiEventRequest.makeBody(record: record, userId: "user", ip: "192.0.2.1", country: "A", city: "B")
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let content = try XCTUnwrap(fields["content"] as? String)
        let values = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any])
        XCTAssertEqual(values["name"] as? String, "year")
        XCTAssertEqual(values["count"] as? Int, 3)
        XCTAssertEqual(values["price"] as? Double, 29.99)
        XCTAssertEqual(fields["city"] as? String, "B")
    }

    func testStrictResponse() throws {
        for body in [#"{"code":0}"#, #"{"code":0.0}"#] {
            try ApiEventRequest.validate(status: 200, data: Data(body.utf8))
        }
        for body in [#"{"code":"0"}"#, #"{"code":false}"#, #"{"code":-1}"#, #"{"code":null}"#, "{}", "[]", ""] {
            XCTAssertThrowsError(try ApiEventRequest.validate(status: 200, data: Data(body.utf8)))
        }
        for status in [201, 204, 400, 500] {
            XCTAssertThrowsError(try ApiEventRequest.validate(status: status, data: Data(#"{"code":0}"#.utf8)))
        }
    }

    func testPageExitKeepsExtraAndTime() throws {
        var tracker = PageTracker()
        let extra: [String: QSEventValue] = ["source": "home"]
        XCTAssertNil(tracker.record(event: ExampleEvent.model(type: .pageIn, extra: extra)))
        let exit = try XCTUnwrap(tracker.record(event: ExampleEvent.model(code: "new", type: .pageIn)))
        XCTAssertEqual(exit.code, "home")
        XCTAssertEqual(exit.belongPage, "home")
        XCTAssertEqual(exit.type, .pageOut)
        XCTAssertEqual(exit.timestamp, 1233)
        XCTAssertEqual(exit.extra, extra)
        XCTAssertEqual(tracker.current?.code, "new")
    }

    func testManualPageExitOnlyClearsMatchingPage() {
        var tracker = PageTracker()
        _ = tracker.record(event: ExampleEvent.model(type: .pageIn))
        _ = tracker.record(event: ExampleEvent.model(code: "other", type: .pageOut))
        XCTAssertEqual(tracker.current?.code, "home")
        _ = tracker.record(event: ExampleEvent.model(type: .pageOut))
        XCTAssertNil(tracker.current)
        XCTAssertNil(tracker.record(event: ExampleEvent.model(code: "next", type: .pageIn)))
    }

    func testFirebaseNamesAndValues() {
        for invalid in ["", "a b", "1click", "ga_test", "Google_foo", "firebase_bar", "first_open", String(repeating: "x", count: 41)] {
            XCTAssertFalse(FirebaseEventReporter.isValid(code: invalid, extra: nil))
        }
        XCTAssertTrue(FirebaseEventReporter.isValid(code: "click_123", extra: ["source": "home", "n": 1]))
        XCTAssertFalse(FirebaseEventReporter.isValid(code: "click", extra: ["bad key": 1]))
        XCTAssertFalse(FirebaseEventReporter.isValid(code: "click", extra: ["v": .double(.infinity)]))
        XCTAssertFalse(FirebaseEventReporter.isValid(code: "click", extra: Dictionary(uniqueKeysWithValues: (0...25).map { ("v\($0)", .integer($0)) })))
    }

    func testFirebaseRejectsBrokenConfiguration() {
        var config = ["GOOGLE_APP_ID": "1:123:ios:0123456789abcdef", "GCM_SENDER_ID": "123",
                      "BUNDLE_ID": "test.app", "API_KEY": "sample", "PROJECT_ID": "test"]
        XCTAssertTrue(FirebaseEventReporter.validConfiguration(config, bundleID: "test.app"))
        XCTAssertFalse(FirebaseEventReporter.validConfiguration(config, bundleID: "other.app"))
        config["GOOGLE_APP_ID"] = "invalid"
        XCTAssertFalse(FirebaseEventReporter.validConfiguration(config, bundleID: "test.app"))
    }

    func testBackoffCapsWithoutOverflow() {
        XCTAssertEqual([0, 1, 2, 3, 4, 8, 9, Int.max].map { RetryPolicy.delay(previousFailures: $0) },
                       [5, 10, 20, 40, 80, 1280, 1800, 1800])
    }

    func testCallbacksOnMainThread() async {
        let done = expectation(description: "回调")
        let original = ExampleEvent.model()
        EventCallbacks(success: { XCTFail() }, failure: { error, event in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(error, .userIdUnavailable)
            XCTAssertEqual(original, event)
            done.fulfill()
        }).finish(event: original, error: .userIdUnavailable)
        await fulfillment(of: [done], timeout: 3)
    }
}
