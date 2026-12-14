import Foundation
import QSAesEncrypt
import QSIpLocation
import QSJSONParser
import QSSharedPreferences
import XCTest
@testable import QSUserRegister

final class QSUserRegisterTests: XCTestCase {
    /// System Funcs

    override func tearDown() {
        QSSharedPreferences.remove(key: UserRegisterManager.storageKey(userId: deviceID))
        super.tearDown()
    }

    /// Custom Funcs

    func testUnconfiguredAndBlankUserDoNotReserveTask() async {
        let manager = UserRegisterManager()
        let unconfigured = await start(manager: manager)
        XCTAssertNil(unconfigured)
        await manager.configure(config: config())
        let empty = await start(manager: manager, userId: " \t\n")
        XCTAssertNil(empty)
        let valid = await start(manager: manager)
        XCTAssertNotNil(valid)
    }

    func testConcurrentCallsOnlyStartOncePerUser() async {
        let manager = UserRegisterManager()
        await manager.configure(config: config())
        let id = deviceID
        let accepted = await withTaskGroup(of: String?.self) { group in
            for _ in 0..<100 {
                group.addTask {
                    guard await manager.beginLookup() else { return nil }
                    return await manager.start(userId: id, fcmId: "", locale: "", pushState: false)?.userId
                }
            }
            var users: [String] = []
            for await user in group {
                if let user { users.append(user) }
            }
            return users.sorted()
        }
        XCTAssertEqual(accepted, [deviceID])
    }

    func testLookupRetriesAndKeepsOriginalConfig() async {
        let manager = UserRegisterManager()
        await manager.configure(config: config())
        let reserved = await manager.beginLookup()
        XCTAssertTrue(reserved)
        await manager.configure(config: config(url: "https://changed.example"))
        let duplicate = await manager.beginLookup()
        XCTAssertFalse(duplicate)
        var attempts = 0
        let id = await UserRegisterRetry.resolveUserId {
            attempts += 1
            return attempts == 1 ? nil : "device"
        }
        let request = await manager.start(userId: id, fcmId: "fcm", locale: "en", pushState: false)
        XCTAssertEqual(request?.userId, "device")
        XCTAssertEqual(request?.config.apiUrl, "https://example.com")
        XCTAssertEqual(attempts, 2)
    }

    func testReconfigurationAndPerUserPersistence() async {
        let manager = UserRegisterManager()
        await manager.configure(config: config())
        let first = await start(manager: manager)
        await manager.configure(config: config(url: "https://changed.example"))
        let duplicate = await start(manager: manager)
        let second = await start(manager: manager, userId: deviceID + "-other")
        XCTAssertNil(duplicate)
        XCTAssertEqual(first?.config.apiUrl, "https://example.com")
        XCTAssertEqual(first?.fcmId, "")
        XCTAssertEqual(second?.config.apiUrl, "https://changed.example")
        await manager.finish(userId: deviceID, success: true)
        let stillActive = await start(manager: manager, userId: deviceID + "-other")
        XCTAssertNil(stillActive)
        await manager.finish(userId: deviceID + "-other", success: false)
        let retry = await start(manager: manager, userId: deviceID + "-other")
        XCTAssertNotNil(retry)

        let restarted = UserRegisterManager()
        await restarted.configure(config: config())
        let key = UserRegisterManager.storageKey(userId: deviceID)
        XCTAssertFalse(key.contains(deviceID))
        XCTAssertEqual(QSSharedPreferences.getBool(key: key), true)
        let reported = await start(manager: restarted)
        let pending = await start(manager: restarted, userId: deviceID + "-other")
        XCTAssertNil(reported)
        XCTAssertNotNil(pending)
    }

    func testInvalidConfigurationDoesNotReusePreviousEndpoint() async {
        let manager = UserRegisterManager()
        await manager.configure(config: config())
        for invalid in [config(url: "bad"), config(id: "push"), config(id: " "), config(key: "短")] {
            await manager.configure(config: invalid)
            let request = await start(manager: manager)
            XCTAssertNil(request)
        }
        await manager.configure(config: config())
        let valid = await start(manager: manager)
        XCTAssertNotNil(valid)
    }

    func testMatchesDartRegistrationCiphertext() throws {
        // Flutter 参考插件所用 encrypt 库，以相同的 AES-CBC 密钥、IV 和 UTF-8 字节生成。
        let json = #"{"uid":"用户","fcm":"","push":true,"token":"apple"}"#
        let expected = "ZISCJ3b3SY0KGca48x1FBism08RmjkLnycWNWUIcszz4JXiyfnEeZ0P7P7816WWQ6MKX12Gj+P9z9HdD+6xggQ=="
        let encrypted = try QSAesEncrypt.encrypt(
            secretKey: config().aesSecretKey, iv: config().aesIv, content: json
        )
        XCTAssertEqual(encrypted, expected)
        XCTAssertEqual(try decrypt(data: expected)["uid"] as? String, "用户")
    }

    func testEncryptedMappingAndPushBoolean() throws {
        let request = UserRegisterRequest(
            config: config(), userId: "用户", fcmId: "fcm", locale: "zh_CN", pushState: true
        )
        let location = QSIpLocationModel(
            ip: "192.0.2.1", countryName: "CN", regionName: "广东", cityName: "深圳", timezone: "Asia/Shanghai"
        )
        let encrypted = try request.encryptedContent(
            token: "token", location: location,
            appVersion: "1.0", deviceType: "ios", deviceModel: "iPhone16,2", deviceOSVersion: "iOS 18.0"
        )
        let json = try decrypt(data: encrypted)
        let expected: [String: Any] = [
            "uid": "用户", "fcm": "fcm", "app": "1.0", "type": "ios", "platform": "iPhone16,2",
            "os": "iOS 18.0", "tz": "Asia/Shanghai", "lang": "zh_CN", "country": "CN", "state": "广东",
            "city": "深圳", "ip": "192.0.2.1", "push": true, "token": "token"
        ]
        XCTAssertEqual(json as NSDictionary, expected as NSDictionary)
        let push = try XCTUnwrap(json["push"] as? NSNumber)
        XCTAssertEqual(CFGetTypeID(push), CFBooleanGetTypeID())
    }

    func testMissingLocationAndOmittedToken() throws {
        let request = UserRegisterRequest(
            config: config(), userId: deviceID, fcmId: "", locale: "", pushState: false
        )
        for token in [nil, ""] {
            let data = try request.encryptedContent(
                token: token, location: nil, appVersion: "1", deviceType: "watchos",
                deviceModel: "model", deviceOSVersion: "version"
            )
            let json = try decrypt(data: data)
            for key in ["fcm", "lang", "country", "state", "city", "ip", "tz"] {
                XCTAssertEqual(json[key] as? String, "")
            }
            XCTAssertNil(json["token"])
            XCTAssertEqual(json.count, 13)
        }
    }

    func testTimeoutDoesNotWaitForSharedOperation() async {
        let shared = Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            return "late"
        }
        defer { shared.cancel() }
        let start = Date()
        let late = await UserRegisterTimeout.value(seconds: 1) { await shared.value }
        XCTAssertNil(late)
        XCTAssertEqual(Date().timeIntervalSince(start), 1, accuracy: 0.6)
        XCTAssertFalse(shared.isCancelled)
        let immediate = await UserRegisterTimeout.value(seconds: 10) { "ok" }
        XCTAssertEqual(immediate, "ok")
    }

    func testCancellationStopsPendingLookup() async {
        let cancelled = expectation(description: "取消本次 Token 查询")
        let ready = expectation(description: "开始等待")
        let task = Task {
            await UserRegisterTimeout.value(seconds: 5) {
                ready.fulfill()
                do {
                    try await Task.sleep(nanoseconds: 10_000_000_000)
                } catch {
                    cancelled.fulfill()
                }
                return "late"
            }
        }
        await fulfillment(of: [ready], timeout: 2)
        task.cancel()
        await fulfillment(of: [cancelled], timeout: 2)
        let result = await task.value
        XCTAssertNil(result)
    }

    func testOnlyNumericZeroIsSuccess() throws {
        for value in ["0", "0.0", "false", "true", "null", "1", "-1", "0.1", "\"0\""] {
            let json = try JSONParser.dictionary(from: "{\"code\":\(value)}")
            XCTAssertEqual(UserRegisterRequest.isSuccess(statusCode: 200, response: json), ["0", "0.0"].contains(value))
        }
        for status in [201, 204, 400, 500] {
            XCTAssertFalse(UserRegisterRequest.isSuccess(statusCode: status, response: ["code": 0]))
        }
        XCTAssertFalse(UserRegisterRequest.isSuccess(statusCode: 200, response: [:]))
        XCTAssertFalse(UserRegisterRequest.isSuccess(statusCode: 200, response: [0]))
    }

    func testPostRetriesIdenticalCiphertext() async throws {
        let encrypted = try QSAesEncrypt.encrypt(
            secretKey: config().aesSecretKey, iv: config().aesIv, content: #"{"test":true}"#
        )
        let server = try ReportTestServer(expectedData: encrypted)
        let request = UserRegisterRequest(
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
        var retry = UserRegisterRetry()
        XCTAssertEqual((1...8).map { _ in retry.nextDelay() }, [2, 5, 10, 20, 40, 60, 60, 60])
    }

    private func start(manager: UserRegisterManager, userId: String? = nil) async -> UserRegisterRequest? {
        guard await manager.beginLookup() else { return nil }
        return await manager.start(userId: userId ?? deviceID, fcmId: "", locale: "", pushState: true)
    }

    private func decrypt(data: String) throws -> [String: Any] {
        let config = config()
        let text = try QSAesEncrypt.decrypt(secretKey: config.aesSecretKey, iv: config.aesIv, ciphertext: data)
        return try JSONParser.dictionary(from: text)
    }

    private func config(
        url: String = "https://example.com", id: String = "uid", key: String = "1234567890123456"
    ) -> UserRegisterConfig {
        UserRegisterConfig(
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

    private let deviceID = "QSUserRegisterTests.\(UUID().uuidString)"
}
