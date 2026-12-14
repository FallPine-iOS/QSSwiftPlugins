import Foundation
import QSAesEncrypt
import QSJSONParser
import QSNetRequest
import QSDeviceInfo
import QSIpLocation
#if os(iOS) || os(macOS) || os(visionOS)
import QSAsaAttributionInfo
#endif

struct SubscriptionReportRequest: Sendable {
    /// System Funcs

    init(config: SubscriptionReportConfig) throws {
        self.config = config
        store = try SubscriptionReportStore(config: config)
    }

    /// Custom Funcs

    /// nil 表示设备标识暂不可用，保留原始任务稍后重试。
    func prepare(input: SubscriptionReportInput) async throws -> String? {
        guard let userId = await QSDeviceInfo.getUserId(),
              !userId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        async let location = QSIpLocation.getIpLocation()
        #if os(iOS) || os(macOS) || os(visionOS)
        let token = await Self.attributionToken { await QSAsaAttributionInfo.getAttributionToken() }
        #else
        let token = ""
        #endif
        let version = await QSDeviceInfo.getDeviceOSVersion()
        let timezone = await location?.timezone ?? ""
        try Task.checkCancellation()
        return try encryptedContent(
            input: input, userId: userId, token: token, timezone: timezone,
            appVersion: QSDeviceInfo.getAppVersion(), deviceType: QSDeviceInfo.getDeviceType(),
            deviceModel: QSDeviceInfo.getDeviceModel(), deviceOSVersion: version
        )
    }

    static func attributionToken(lookup: @escaping @Sendable () async -> String?) async -> String {
        // 取消当前等待者，其他插件对共享 ASA 请求的等待不受影响。
        await withTaskGroup(of: String.self) { group in
            group.addTask { await lookup() ?? "" }
            group.addTask {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                return ""
            }
            let token = await group.next()
            group.cancelAll()
            return token ?? ""
        }
    }

    func encryptedContent(
        input: SubscriptionReportInput, userId: String, token: String, timezone: String,
        appVersion: String, deviceType: String, deviceModel: String, deviceOSVersion: String
    ) throws -> String {
        let names = config.names
        let params = [
            names.userId: userId,
            names.fcmId: input.fcmId,
            names.appVersion: appVersion,
            names.deviceType: deviceType,
            names.deviceModel: deviceModel,
            names.deviceOSVersion: deviceOSVersion,
            names.locale: input.locale,
            names.timezone: timezone,
            names.attributionToken: token,
            names.originTransactionId: input.originTransactionId,
            names.originalPurchaseDateMs: String(input.originalPurchaseDateMs)
        ]
        return try QSAesEncrypt.encrypt(
            secretKey: config.aesSecretKey, iv: config.aesIv,
            content: JSONParser.string(from: params)
        )
    }

    func post(data: String) async -> Bool {
        do {
            let response = try await NetRequest.requestJSON(
                url: config.apiUrl, method: .post, parameters: ["data": data],
                encoding: .json, headers: ["sct": config.aesSctToken]
            )
            return Self.isSuccess(response: response.value)
        } catch {
            return false
        }
    }

    static func isSuccess(response: Any) -> Bool {
        guard let json = response as? [String: Any], let code = json["code"] as? NSNumber,
              CFGetTypeID(code) != CFBooleanGetTypeID() else { return false }
        return code == 0
    }

    /// Properties

    let config: SubscriptionReportConfig
    let store: SubscriptionReportStore
}
