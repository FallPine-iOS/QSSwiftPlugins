import Foundation
import QSAesEncrypt
import QSIpLocation
import QSJSONParser
import XCTest
@testable import QSAttributionReport

final class QSAttributionReportTests: XCTestCase {
    /// System Funcs

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    /// Custom Funcs

    func testUnconfiguredAndBlankUserDoNotReserveTask() async {
        let manager = makeManager()
        let unconfigured = await start(manager: manager)
        XCTAssertNil(unconfigured)
        await manager.configure(config: config())
        let empty = await start(manager: manager, userId: " \t\n")
        XCTAssertNil(empty)
        let valid = await start(manager: manager)
        XCTAssertNotNil(valid)
    }

    func testConcurrentCallsOnlyStartOncePerUser() async {
        let manager = makeManager()
        await manager.configure(config: config())
        let accepted = await withTaskGroup(of: String?.self) { group in
            for _ in 0..<100 {
                group.addTask {
                    guard await manager.beginLookup() else { return nil }
                    return await manager.start(userId: "A", fcmId: "", locale: "", pushState: false)?.userId
                }
            }
            var users: [String] = []
            for await user in group {
                if let user { users.append(user) }
            }
            return users.sorted()
        }
        XCTAssertEqual(accepted, ["A"])
    }

    func testLookupRetriesAndKeepsOriginalConfig() async {
        let manager = makeManager()
        await manager.configure(config: config())
        let reserved = await manager.beginLookup()
        XCTAssertTrue(reserved)
        await manager.configure(config: config(url: "https://changed.example"))
        let duplicate = await manager.beginLookup()
        XCTAssertFalse(duplicate)
        var attempts = 0
        let id = await AttributionReportRetry.resolveUserId {
            attempts += 1
            return attempts == 1 ? nil : "device"
        }
        let request = await manager.start(userId: id, fcmId: "fcm", locale: "en", pushState: false)
        XCTAssertEqual(request?.userId, "device")
        XCTAssertEqual(request?.config.apiUrl, "https://example.com")
        XCTAssertEqual(attempts, 2)
    }

    func testReconfigurationAndPerUserPersistence() async {
        let manager = makeManager()
        await manager.configure(config: config())
        let first = await start(manager: manager)
        await manager.configure(config: config(url: "https://changed.example"))
        let duplicate = await start(manager: manager)
        let second = await start(manager: manager, userId: "B")
        XCTAssertNil(duplicate)
        XCTAssertEqual(first?.config.apiUrl, "https://example.com")
        XCTAssertEqual(first?.fcmId, "")
        XCTAssertEqual(second?.config.apiUrl, "https://changed.example")
        await manager.finish(userId: "A", success: true)
        let stillActive = await start(manager: manager, userId: "B")
        XCTAssertNil(stillActive)
        await manager.finish(userId: "B", success: false)
        let retry = await start(manager: manager, userId: "B")
        XCTAssertNotNil(retry)

        let restarted = makeManager()
        await restarted.configure(config: config())
        let reported = await start(manager: restarted)
        let pending = await start(manager: restarted, userId: "B")
        XCTAssertNil(reported)
        XCTAssertNotNil(pending)
    }

    func testFailedReportDoesNotMarkSuccess() async {
        let manager = makeManager()
        await manager.configure(config: config())
        let first = await start(manager: manager)
        XCTAssertNotNil(first)
        await manager.finish(userId: "A", success: false)
        let retry = await start(manager: manager)
        XCTAssertNotNil(retry)
        let restarted = makeManager()
        await restarted.configure(config: config())
        let afterRestart = await start(manager: restarted)
        XCTAssertNotNil(afterRestart)
    }

    func testInvalidConfigurationDoesNotReusePreviousEndpoint() async {
        let manager = makeManager()
        await manager.configure(config: config())
        for invalid in [config(url: "bad"), config(id: "push"), config(id: "token"), config(id: " "), config(key: "短")] {
            await manager.configure(config: invalid)
            let request = await start(manager: manager)
            XCTAssertNil(request)
        }
        await manager.configure(config: config())
        let valid = await start(manager: manager)
        XCTAssertNotNil(valid)
    }

    func testEncryptedPayloadContainsTokenAndThirteenOtherFields() throws {
        let request = AttributionReportRequest(
            config: config(), userId: "用户", fcmId: "fcm", locale: "zh_CN", pushState: true
        )
        let location = QSIpLocationModel(
            ip: "192.0.2.1", countryName: "CN", regionName: "广东", cityName: "深圳", timezone: "Asia/Shanghai"
        )
        let encrypted = try request.encryptedContent(
            token: "asa-token", location: location,
            appVersion: "1.0", deviceType: "ios", deviceModel: "iPhone16,2", deviceOSVersion: "iOS 18.0"
        )
        let json = try decrypt(data: encrypted)
        let expected: [String: Any] = [
            "uid": "用户", "fcm": "fcm", "app": "1.0", "type": "ios", "platform": "iPhone16,2",
            "os": "iOS 18.0", "tz": "Asia/Shanghai", "lang": "zh_CN", "country": "CN", "state": "广东",
            "city": "深圳", "ip": "192.0.2.1", "push": true, "token": "asa-token"
        ]
        XCTAssertEqual(json.count, 14)
        XCTAssertEqual(json as NSDictionary, expected as NSDictionary)
        let push = try XCTUnwrap(json["push"] as? NSNumber)
        XCTAssertEqual(CFGetTypeID(push), CFBooleanGetTypeID())
    }

    func testMissingLocationKeepsTokenAndEmptyFields() throws {
        let request = AttributionReportRequest(
            config: config(), userId: "A", fcmId: "", locale: "", pushState: false
        )
        let data = try request.encryptedContent(
            token: "asa-token", location: nil, appVersion: "1",
            deviceType: "ios", deviceModel: "model", deviceOSVersion: "version"
        )
        let json = try decrypt(data: data)
        XCTAssertEqual(json["token"] as? String, "asa-token")
        for key in ["fcm", "lang", "country", "state", "city", "ip", "tz"] {
            XCTAssertEqual(json[key] as? String, "")
        }
    }

    func testInvalidKeyFailsEncryption() throws {
        let request = AttributionReportRequest(
            config: config(key: "短"), userId: "A", fcmId: "", locale: "", pushState: false
        )
        XCTAssertThrowsError(try request.encryptedContent(
            token: "asa-token", location: nil, appVersion: "1",
            deviceType: "ios", deviceModel: "model", deviceOSVersion: "version"
        ))
    }

    func testOnlyNumericZeroIsSuccess() throws {
        for value in ["0", "0.0", "false", "true", "null", "1", "-1", "0.1", "\"0\""] {
            let json = try JSONParser.dictionary(from: "{\"code\":\(value)}")
            XCTAssertEqual(AttributionReportRequest.isSuccess(response: json), ["0", "0.0"].contains(value))
        }
        XCTAssertFalse(AttributionReportRequest.isSuccess(response: [:]))
        XCTAssertFalse(AttributionReportRequest.isSuccess(response: [0]))
    }

    func testPostRetriesIdenticalCiphertext() async throws {
        let encrypted = try QSAesEncrypt.encrypt(
            secretKey: config().aesSecretKey, iv: config().aesIv, content: #"{"test":true}"#
        )
        let server = try ReportTestServer(expectedData: encrypted)
        let request = AttributionReportRequest(
            config: config(url: server.url), userId: "A", fcmId: "", locale: "", pushState: true
        )
        let success = await withTaskGroup(of: Bool.self) { group in
            group.addTask { await request.upload(data: encrypted) }
            group.addTask {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                return false
            }
            let result = await group.next()
            group.cancelAll()
            return result == true
        }
        XCTAssertTrue(success)
        XCTAssertEqual(server.requestCount, 2)
    }

    func testRetryDelayCapsAtOneMinute() {
        var retry = AttributionReportRetry()
        XCTAssertEqual((1...8).map { _ in retry.nextDelay() }, [2, 5, 10, 20, 40, 60, 60, 60])
    }

    private func makeManager() -> AttributionReportManager {
        AttributionReportManager(defaults: UserDefaults(suiteName: suite)!)
    }

    private func start(manager: AttributionReportManager, userId: String = "A") async -> AttributionReportRequest? {
        guard await manager.beginLookup() else { return nil }
        return await manager.start(userId: userId, fcmId: "", locale: "", pushState: true)
    }

    private func decrypt(data: String) throws -> [String: Any] {
        let config = config()
        let text = try QSAesEncrypt.decrypt(secretKey: config.aesSecretKey, iv: config.aesIv, ciphertext: data)
        return try JSONParser.dictionary(from: text)
    }

    private func config(
        url: String = "https://example.com", id: String = "uid", key: String = "1234567890123456"
    ) -> AttributionReportConfig {
        AttributionReportConfig(
            apiUrl: url,
            names: .init(
                userId: id, fcmId: "fcm", appVersion: "app", deviceType: "type", deviceModel: "platform",
                deviceOSVersion: "os", timezone: "tz", locale: "lang", ipCountry: "country", ipState: "state",
                ipCity: "city", ipAddress: "ip", pushState: "push", attributionToken: "token"
            ),
            aesSecretKey: key, aesIv: "abcdefghijklmnop", aesSctToken: "sct-value"
        )
    }

    /// Properties

    private let suite = "QSAttributionReportTests.\(UUID().uuidString)"
}
