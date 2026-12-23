import XCTest
@testable import QSEventAnalytics

final class EventTests: XCTestCase {
    func testAllEventTypes() {
        let types = QSApiEventType.allCases
        XCTAssertEqual(types.map(\.typeCode), [
            "in", "out", "in", "out", "in", "out", "load", "click", "click",
            "load", "load", "load", "load", "load", "load", "error"
        ])
        XCTAssertEqual(types.map { $0.eventName(name: "A") }, [
            "A", "A", "进入-【A】", "离开-【A】", "显示-【A】", "关闭-【A】", "元素曝光-A",
            "点击-A", "值改变-A", "手势操作-A", "任务开始-A", "任务成功-A", "任务失败-A",
            "任务取消-A", "状态-A", "错误-A"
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
        let content = try XCTUnwrap(json["content"] as? String)
        let values = try JSONDecoder().decode([String: String].self, from: Data(content.utf8))
        XCTAssertNotNil(UUID(uuidString: values["event_id"] ?? ""))
        XCTAssertEqual(values["app_version"], "1.0")
        for field in ["ip", "country", "city", "page"] { XCTAssertEqual(json[field] as? String, "") }
        XCTAssertNil(json["eventId"])
    }

    func testExplicitAppVersionOverridesDefaultInApiAndFirebase() throws {
        let record = ExampleEvent.record(extra: ["app_version": "9.9.9"])
        let body = try ApiEventRequest.makeBody(record: record, userId: "uid-1", ip: "", country: "", city: "")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let content = try XCTUnwrap(json["content"] as? String)
        let values = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any])
        XCTAssertEqual(values["app_version"] as? String, "9.9.9")

        let firebaseParams = try XCTUnwrap(FirebaseEventReporter.parameters(from: record.event.extra, appVersion: record.appVersion))
        XCTAssertEqual(firebaseParams["app_version"] as? String, "9.9.9")
        XCTAssertNil(firebaseParams["event_id"])
    }

    func testTypedExtraSurvivesStorageAndUpload() throws {
        let extra: [String: QSEventValue] = ["name": "year", "count": 3, "price": 29.99, "zero": .double(0),
            "is_vip": true, "blocked": false, "ids": ["周", "a,b", "quoted\""], "event_id": "override"]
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
        XCTAssertEqual(values["event_id"] as? String, record.id.uuidString)
        XCTAssertEqual(values["is_vip"] as? Int, 1)
        XCTAssertEqual(values["blocked"] as? Int, 0)
        let list = try XCTUnwrap(values["ids"] as? String)
        XCTAssertEqual(try JSONDecoder().decode([String].self, from: Data(list.utf8)), ["周", "a,b", "quoted\""])
        XCTAssertTrue(content.contains("\"is_vip\":1"))
        XCTAssertTrue(content.contains("\"blocked\":0"))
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

    func testFirebaseChecksCodeAndConvertsParameters() throws {
        for invalid in ["", "a b", "1click", "ga_test", "Google_foo", "中文", "firebase_bar", "first_open", String(repeating: "x", count: 41)] {
            XCTAssertFalse(FirebaseEventReporter.isValid(code: invalid))
        }
        XCTAssertTrue(FirebaseEventReporter.isValid(code: "click_123"))
        XCTAssertTrue(FirebaseEventReporter.isValid(code: String(repeating: "x", count: 40)))

        let defaultOnly = try XCTUnwrap(FirebaseEventReporter.parameters(from: nil, appVersion: "2.3.4"))
        XCTAssertEqual(defaultOnly.count, 1)
        XCTAssertEqual(defaultOnly["app_version"] as? String, "2.3.4")

        let extra: [String: QSEventValue] = [
            "event_id": "should_skip",
            "title": "home",
            "count": 3,
            "price": 19.5,
            "is_vip": true,
            "blocked": false,
            "tags": ["a", "b"],
            "bad_nan": .double(.nan),
            "firebase_reserved": "skip",
            "google_reserved": "skip",
            "ga_reserved": "skip",
            "1digit": "skip",
            "中文": "skip",
            String(repeating: "k", count: 41): "skip"
        ]
        let params = try XCTUnwrap(FirebaseEventReporter.parameters(from: extra, appVersion: "2.3.4"))
        XCTAssertNil(params["event_id"])
        XCTAssertEqual(params["app_version"] as? String, "2.3.4")
        XCTAssertEqual(params["title"] as? String, "home")
        XCTAssertEqual(params["count"] as? Int, 3)
        XCTAssertEqual(params["price"] as? Double, 19.5)
        XCTAssertEqual(params["is_vip"] as? Int, 1)
        XCTAssertEqual(params["blocked"] as? Int, 0)
        let tags = try XCTUnwrap(params["tags"] as? String)
        XCTAssertEqual(try JSONDecoder().decode([String].self, from: Data(tags.utf8)), ["a", "b"])
        for skipped in ["bad_nan", "firebase_reserved", "google_reserved", "ga_reserved", "1digit", "中文", String(repeating: "k", count: 41)] {
            XCTAssertNil(params[skipped])
        }
    }

    func testFailureClassification() {
        for status in [400, 401, 403, 404, 422] {
            XCTAssertFalse(RetryPolicy.shouldRetry(error: .httpStatus(status)))
        }
        for error: QSEventAnalyticsError in [.network, .invalidResponse, .businessCode(1001), .userIdUnavailable,
                                              .httpStatus(408), .httpStatus(429), .httpStatus(500), .httpStatus(599)] {
            XCTAssertTrue(RetryPolicy.shouldRetry(error: error))
        }
        XCTAssertFalse(RetryPolicy.shouldRetry(error: .encoding))
        XCTAssertFalse(RetryPolicy.shouldRetry(error: .invalidEvent))
        XCTAssertEqual(RetryPolicy.initializationDelays, [5, 10, 30, 60, 120])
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
}
