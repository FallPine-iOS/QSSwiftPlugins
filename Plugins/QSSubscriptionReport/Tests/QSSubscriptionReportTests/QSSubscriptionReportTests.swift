import CryptoKit
import Foundation
import QSAesEncrypt
import QSJSONParser
import QSSharedPreferences
import XCTest
@testable import QSSubscriptionReport

final class QSSubscriptionReportTests: XCTestCase {
    /// System Funcs

    override func tearDown() {
        for id in [transactionId, transactionId + "-other"] {
            if let store = try? SubscriptionReportStore(config: config()) {
                QSSharedPreferences.remove(key: store.storageKey(transactionId: id))
            }
        }
        super.tearDown()
    }

    /// Custom Funcs

    func testUnconfiguredAndInvalidInput() async {
        let manager = SubscriptionReportManager()
        let missing = await manager.enqueue(input: input())
        XCTAssertNil(missing)
        _ = await manager.configure(config: config())
        for value in [input(id: " \n"), input(timestamp: 0), input(timestamp: -1)] {
            let rejected = await manager.enqueue(input: value)
            XCTAssertNil(rejected)
        }
        for invalid in [config(url: "invalid"), config(uid: " "), config(uid: "fcm"),
                        config(secret: "short"), config(iv: "short"), config(token: "bad\nheader")] {
            _ = await manager.configure(config: invalid)
            let rejected = await manager.enqueue(input: input())
            XCTAssertNil(rejected)
        }
    }

    func testConcurrentEnqueueAndRepeatedConfigure() async {
        let manager = SubscriptionReportManager()
        let settings = config()
        _ = await manager.configure(config: settings)
        let first = input()
        let second = input(id: transactionId + "-other")
        let accepted = await withTaskGroup(of: String?.self) { group in
            for index in 0..<100 {
                group.addTask {
                    await manager.enqueue(input: index.isMultiple(of: 2) ? first : second)?.id
                }
            }
            var ids: [String] = []
            for await id in group {
                if let id { ids.append(id) }
            }
            return ids
        }
        XCTAssertEqual(accepted.count, 2)
        XCTAssertEqual(Set(accepted).count, 2)
        let repeated = await manager.configure(config: settings)
        XCTAssertTrue(repeated.isEmpty)
    }

    func testDraftEncryptedBeforeLookupAndRestoredWithRotatedToken() async throws {
        let settings = config()
        let manager = SubscriptionReportManager()
        _ = await manager.configure(config: settings)
        let pending = await manager.enqueue(input: input())
        let job = try XCTUnwrap(pending)
        let raw = try XCTUnwrap(QSSharedPreferences.getData(key: job.id))
        for value in [transactionId, "push-secret", settings.aesSecretKey, settings.aesIv,
                      settings.aesSctToken, settings.apiUrl] {
            XCTAssertNil(raw.range(of: Data(value.utf8)))
            XCTAssertFalse(job.id.contains(value))
        }

        let restarted = SubscriptionReportManager()
        for incompatible in [config(uid: "new-user"),
                             config(secret: "9876543210987654"), config(iv: "0123456789123456")] {
            let jobs = await restarted.configure(config: incompatible)
            XCTAssertTrue(jobs.isEmpty)
            let duplicate = await restarted.enqueue(input: input())
            XCTAssertNil(duplicate)
            XCTAssertEqual(QSSharedPreferences.getData(key: job.id), raw)
        }
        let restored = await restarted.configure(config: config(token: "refreshed"))
        XCTAssertEqual(restored.count, 1)
        let recovered = try XCTUnwrap(restored.first)
        XCTAssertEqual(recovered.request.config.aesSctToken, "refreshed")
        guard case .preparing(let draft) = recovered.record.stage else { return XCTFail("准备任务丢失") }
        XCTAssertEqual(draft.originTransactionId, transactionId)
        XCTAssertEqual(draft.fcmId, "push-secret")
        XCTAssertEqual(draft.originalPurchaseDateMs, 1_710_000_000_123)
        XCTAssertEqual(draft.locale, "zh_CN")
    }

    func testCorruptRecordDoesNotPreventOtherRecovery() async throws {
        let manager = SubscriptionReportManager()
        _ = await manager.configure(config: config())
        let other = input(id: transactionId + "-other")
        let first = await manager.enqueue(input: input())
        let second = await manager.enqueue(input: other)
        let bad = try XCTUnwrap(first)
        let good = try XCTUnwrap(second)
        // 互换密文时校验必须失败，且不会删除原记录。
        let bytes = try XCTUnwrap(QSSharedPreferences.getData(key: good.id))
        QSSharedPreferences.setData(key: bad.id, value: bytes)
        let jobs = await SubscriptionReportManager().configure(config: config())
        XCTAssertEqual(jobs.map { $0.id }, [good.id])
        XCTAssertEqual(QSSharedPreferences.getData(key: bad.id), bytes)
    }

    func testAllElevenFieldsAndStringTimestamp() throws {
        let settings = config()
        let request = try SubscriptionReportRequest(config: settings)
        let data = try request.encryptedContent(
            input: input(current: "never-upload-this-order"), userId: "device-user", token: "", timezone: "",
            appVersion: "1.2", deviceType: "ios", deviceModel: "iPhone16,2", deviceOSVersion: "iOS 18.0"
        )
        let text = try QSAesEncrypt.decrypt(secretKey: settings.aesSecretKey, iv: settings.aesIv, ciphertext: data)
        let values = try JSONParser.dictionary(from: text) as? [String: String]
        XCTAssertEqual(values, [
            "uid": "device-user", "fcm": "push-secret", "app": "1.2", "type": "ios",
            "model": "iPhone16,2", "os": "iOS 18.0", "lang": "zh_CN", "tz": "", "asa": "",
            "original": transactionId, "date": "1710000000123"
        ])
    }

    func testUnsupportedPlatformUsesEmptyToken() async {
        let token = await SubscriptionReportRequest.attributionToken { nil }
        XCTAssertEqual(token, "")
    }

    func testTokenSuccessAndFiveSecondTimeout() async {
        let available = await SubscriptionReportRequest.attributionToken { "token" }
        XCTAssertEqual(available, "token")
        let start = Date()
        let timeout = await SubscriptionReportRequest.attributionToken {
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            return "late"
        }
        XCTAssertEqual(timeout, "")
        XCTAssertEqual(Date().timeIntervalSince(start), 5, accuracy: 1)
    }

    func testSuccessRequiresNumericZero() throws {
        for value in ["0", "0.0", "false", "true", "null", "1", "-1", "0.1", "\"0\""] {
            let json = try JSONParser.dictionary(from: "{\"code\":\(value)}")
            XCTAssertEqual(SubscriptionReportRequest.isSuccess(response: json), ["0", "0.0"].contains(value))
        }
        XCTAssertFalse(SubscriptionReportRequest.isSuccess(response: [:]))
        XCTAssertFalse(SubscriptionReportRequest.isSuccess(response: [0]))
    }

    func testRetrySchedule() throws {
        var record = SubscriptionReportRecord(stage: .preparing(input()))
        for seconds: Double in [2, 5, 10, 20, 40, 60, 60, 60] {
            record.scheduleRetry()
            let date = try XCTUnwrap(record.nextRetry)
            XCTAssertEqual(date.timeIntervalSinceNow, seconds, accuracy: 0.2)
        }
        XCTAssertEqual(record.failureCount, 8)
    }

    func testMissingUserIdRetryAndUploadRecovery() async throws {
        let data = try QSAesEncrypt.encrypt(
            secretKey: config().aesSecretKey, iv: config().aesIv, content: #"{"test":true}"#
        )
        let server = try ReportTestServer(expectedData: data)
        let settings = config(url: server.url)
        let manager = SubscriptionReportManager()
        _ = await manager.configure(config: settings)
        let initial = await manager.enqueue(input: input())
        let job = try XCTUnwrap(initial)
        defer { QSSharedPreferences.remove(key: job.id) }
        let lookup = Task { await manager.run(job: job) { _ in nil } }
        defer { lookup.cancel() }
        let waiting = try await waitForFailure(job: job)
        guard case .preparing = waiting.stage else { return XCTFail("缺少用户 ID 时不得发起请求") }
        XCTAssertEqual(server.requestCount, 0)
        let duplicate = await manager.enqueue(input: input())
        XCTAssertNil(duplicate)
        lookup.cancel()
        await lookup.value

        let second = SubscriptionReportManager()
        let restored = await second.configure(config: settings)
        let draft = try XCTUnwrap(restored.first)
        XCTAssertEqual(draft.record.nextRetry, waiting.nextRetry)
        let upload = Task { await second.run(job: draft) { _ in data } }
        defer { upload.cancel() }
        let failed = try await waitForFailure(job: draft, uploading: true)
        guard case .uploading(let payload) = failed.stage else { return XCTFail("请求密文丢失") }
        XCTAssertEqual(payload, data)
        XCTAssertEqual(failed.failureCount, 1)
        XCTAssertEqual(server.requestCount, 1)
        upload.cancel()
        await upload.value

        let third = SubscriptionReportManager()
        let jobs = await third.configure(config: settings)
        let retry = try XCTUnwrap(jobs.first)
        let success = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await third.run(job: retry) { _ in
                    XCTFail("正式请求恢复后不应再次准备数据")
                    return nil
                }
                return true
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 7_000_000_000)
                return false
            }
            let result = await group.next()
            group.cancelAll()
            return result == true
        }
        XCTAssertTrue(success)
        XCTAssertEqual(server.requestCount, 2)
        XCTAssertEqual(QSSharedPreferences.getBool(key: job.id), true)
        XCTAssertNil(QSSharedPreferences.getData(key: job.id))
        let afterSuccess = await third.enqueue(input: input())
        XCTAssertNil(afterSuccess)
        let restarted = SubscriptionReportManager()
        let pending = await restarted.configure(config: settings)
        let duplicateAfterRestart = await restarted.enqueue(input: input())
        XCTAssertTrue(pending.isEmpty)
        XCTAssertNil(duplicateAfterRestart)
        XCTAssertEqual(server.requestCount, 2)
    }

    func testDistinctOrdersAndDestinationsSurviveRestart() async throws {
        let settings = config()
        let original = transactionId
        let renewed = original + "-other"
        let manager = SubscriptionReportManager()
        _ = await manager.configure(config: settings)
        let initial = await manager.enqueue(input: input(current: original))
        let first = try XCTUnwrap(initial)
        let legacy = await manager.enqueue(input: input())
        XCTAssertNil(legacy)
        let next = await manager.enqueue(input: input(current: renewed))
        let second = try XCTUnwrap(next)
        XCTAssertNotEqual(first.id, second.id)
        SubscriptionReportStore.complete(id: first.id)
        let restarted = SubscriptionReportManager()
        let restored = await restarted.configure(config: settings)
        XCTAssertEqual(restored.map(\.id), [second.id])
        guard case .preparing(let draft) = restored.first?.record.stage else { return XCTFail() }
        XCTAssertEqual(draft.transactionId, renewed)
        XCTAssertEqual(draft.originTransactionId, original)
        for current in [nil, " ", original, renewed] {
            let duplicate = await restarted.enqueue(input: input(current: current))
            XCTAssertNil(duplicate)
        }
        let alternate = config(url: settings.apiUrl + "/other")
        let other = await restarted.configure(config: alternate)
        XCTAssertTrue(other.isEmpty)
        for order in [original, renewed] {
            let result = await restarted.enqueue(input: input(current: order))
            let job = try XCTUnwrap(result)
            QSSharedPreferences.remove(key: job.id)
            XCTAssertFalse([first.id, second.id].contains(job.id))
        }
    }

    func testLegacyCiphertextMovesOnlyAfterMatchingConfiguration() async throws {
        let settings = config()
        let store = try SubscriptionReportStore(config: settings)
        let legacy = "QSSubscriptionReport.pending.v1." + Data(SHA256.hash(data: Data(transactionId.utf8))).base64EncodedString()
        defer { QSSharedPreferences.remove(key: legacy) }
        try store.save(record: .init(stage: .uploading("old-request")), id: legacy)
        let manager = SubscriptionReportManager()
        let wrong = await manager.configure(config: config(url: settings.apiUrl + "/other"))
        XCTAssertTrue(wrong.isEmpty)
        XCTAssertTrue(SubscriptionReportStore.contains(id: legacy))
        let restored = await manager.configure(config: settings)
        XCTAssertEqual(restored.map(\.id), [store.storageKey(transactionId: transactionId)])
        guard case .uploading("old-request") = restored.first?.record.stage else { return XCTFail() }
        XCTAssertFalse(SubscriptionReportStore.contains(id: legacy))
        let duplicate = await manager.enqueue(input: input())
        XCTAssertNil(duplicate)
    }

    private func waitForFailure(
        job: SubscriptionReportManager.Job, uploading: Bool = false
    ) async throws -> SubscriptionReportRecord {
        for _ in 0..<300 {
            let record = try job.request.store.load(id: job.id)
            if record.failureCount > 0 {
                if case .uploading = record.stage { return record }
                if !uploading { return record }
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        throw URLError(.timedOut)
    }

    private func input(id: String? = nil, current: String? = nil, timestamp: Int64 = 1_710_000_000_123) -> SubscriptionReportInput {
        SubscriptionReportInput(
            fcmId: "push-secret", originTransactionId: id ?? transactionId,
            originalPurchaseDateMs: timestamp, locale: "zh_CN", transactionId: current
        )
    }

    private func config(
        url: String? = nil, uid: String = "uid", secret: String = "1234567890123456",
        iv: String = "abcdefghijklmnop", token: String = "sct-value"
    ) -> SubscriptionReportConfig {
        SubscriptionReportConfig(
            apiUrl: url ?? "https://example.com/\(transactionId)",
            names: .init(
                userId: uid, fcmId: "fcm", appVersion: "app", deviceType: "type", deviceModel: "model",
                deviceOSVersion: "os", locale: "lang", timezone: "tz", attributionToken: "asa",
                originTransactionId: "original", originalPurchaseDateMs: "date"
            ),
            aesSecretKey: secret, aesIv: iv, aesSctToken: token
        )
    }

    /// Properties

    private let transactionId = UUID().uuidString
}
