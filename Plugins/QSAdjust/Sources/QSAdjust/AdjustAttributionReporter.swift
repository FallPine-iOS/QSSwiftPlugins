import AdjustSdk
import Foundation
import QSAesEncrypt
import QSNetRequest
import QSDeviceInfo
import QSLog
import QSSharedPreferences

@MainActor
final class AdjustAttributionReporter: NSObject, AdjustDelegate {
    /// System Funcs
    nonisolated func adjustAttributionChanged(_ attribution: ADJAttribution?) {
        guard let snapshot = self.snapshot(attribution: attribution) else { return }
        Task { @MainActor in
            QSLog.debug(message: "收到归因变化回调", tag: "Adjust")
            self.enqueue(attribution: snapshot)
        }
    }

    init?(settings: QSAdjustConfig, userID: String) {
        let key = AdjustPolicy.storageKey(userID: userID)
        guard AdjustPolicy.shouldReport(history: settings.hasReportedAttribution,
                                        stored: QSSharedPreferences.getBool(key: key)) else { return nil }
        guard settings.reportConfig.apiParameterNameModel.isValid else {
            QSLog.error(message: "归因字段名为空或重复，无法上传", tag: "Adjust")
            return nil
        }
        config = settings.reportConfig
        self.userID = userID
        successKey = key
        super.init()
    }

    /// Custom Funcs
    func fetchInitial() async {
        var attempt = 0
        while !received {
            let value: Data? = await withCheckedContinuation { continuation in
                Adjust.attribution(withTimeout: 10000) { continuation.resume(returning: self.snapshot(attribution: $0)) }
            }
            guard !received else { return }
            if let value { enqueue(attribution: value); return }
            QSLog.debug(message: "未获取到初始归因，稍后重试", tag: "Adjust")
            await QSAdjust.pause(attempt: attempt)
            attempt += 1
        }
    }

    private func enqueue(attribution: Data) {
        guard needsAttributionReport else { return }
        received = true
        latest = attribution
        guard !reporting else { return }
        reporting = true
        Task {
            defer { reporting = false }
            var attempt = 0
            while let next = latest {
                latest = nil
                let adid: String? = await withCheckedContinuation { continuation in
                    Adjust.adid(withTimeout: 10000) { continuation.resume(returning: $0) }
                }
                do {
                    let body = try payload(attribution: next, adid: adid, userID: userID)
                    QSLog.debug(message: "开始上报归因至业务服务器，已获取 ADID=\(adid?.isEmpty == false)", tag: "Adjust")
                    try await upload(body: body)
                    needsAttributionReport = false
                    latest = nil
                    QSSharedPreferences.setBool(key: successKey, value: true)
                    QSLog.debug(message: "业务服务器已接受归因数据", tag: "Adjust")
                    return
                } catch {
                    QSLog.error(message: "业务归因上报失败，稍后重试，\(error.localizedDescription)", tag: "Adjust")
                    if latest == nil { latest = next }
                    await QSAdjust.pause(attempt: attempt)
                    attempt += 1
                }
            }
        }
    }

    private nonisolated func snapshot(attribution: ADJAttribution?) -> Data? {
        guard let attribution else { return nil }
        let names = config.apiParameterNameModel
        let fields: [String: Any] = [
            names.trackerToken: attribution.trackerToken ?? "",
            names.trackerName: attribution.trackerName ?? "",
            names.network: attribution.network ?? "",
            names.campaign: attribution.campaign ?? "",
            names.campaignId: "",
            names.adgroup: attribution.adgroup ?? "",
            names.adgroupId: "",
            names.creative: attribution.creative ?? "",
            names.creativeId: "",
            names.clickLabel: attribution.clickLabel ?? "",
            names.costType: attribution.costType ?? "",
            names.costAmount: attribution.costAmount?.doubleValue ?? 0,
            names.costCurrency: attribution.costCurrency ?? "",
            names.rawData: attribution.jsonResponse as Any? ?? NSNull()
        ]
        guard JSONSerialization.isValidJSONObject(fields) else { return nil }
        return try? JSONSerialization.data(withJSONObject: fields)
    }

    private func payload(attribution: Data, adid: String?, userID: String) throws -> Data {
        guard var fields = try JSONSerialization.jsonObject(with: attribution) as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        fields[config.apiParameterNameModel.iosAppId] = config.iosAppId
        fields[config.apiParameterNameModel.packageName] = QSDeviceInfo.getBundleId()
        fields[config.apiParameterNameModel.userId] = userID
        fields[config.apiParameterNameModel.adjustAdid] = adid as Any? ?? NSNull()
        fields[config.apiParameterNameModel.platform] = "ios"
        fields[config.apiParameterNameModel.appVersion] = QSDeviceInfo.getAppVersion()
        return try JSONSerialization.data(withJSONObject: fields, options: .sortedKeys)
    }

    private func upload(body: Data) async throws {
        let data = try QSAesEncrypt.encrypt(secretKey: config.aesSecretKey, iv: config.aesIv,
                                             content: String(decoding: body, as: UTF8.self))
        let response = try await NetRequest.requestData(
            url: config.apiUrl, method: .post, parameters: ["data": data],
            encoding: .json, headers: ["sct": config.aesSctToken]
        )
        guard AdjustPolicy.accepted(status: response.statusCode, data: response.value) else {
            throw URLError(.badServerResponse)
        }
    }

    /// Properties
    private nonisolated let config: QSAdjustReportConfig
    private let userID: String
    private let successKey: String
    private var received = false
    private var reporting = false
    private var latest: Data?
    private var needsAttributionReport = true
}
