import Foundation
import QSAesEncrypt
import QSIpLocation
import QSJSONParser
import QSLog
import QSNetRequest
#if os(iOS) || os(macOS) || os(visionOS)
import QSAsaAttributionInfo
import QSDeviceInfo
#endif

struct AttributionReportRequest: Sendable {
    /// Custom Funcs

    #if os(iOS) || os(macOS) || os(visionOS)
    func run() async -> Bool {
        do {
            guard let data = try await prepare() else { return false }
            return await upload(data: data)
        } catch {
            QSLog.error(message: "归因数据序列化或加密失败，停止本次上报。", tag: "QSAttributionReport")
            return false
        }
    }

    private func prepare() async throws -> String? {
        // 两个 ASA 接口各自处理获取失败时的重试，归因字典中的 false 也要上报。
        guard let token = await QSAsaAttributionInfo.getAttributionToken(), !Task.isCancelled,
              let attribution = await QSAsaAttributionInfo.getAttributionInfo(),
              !attribution.isEmpty else { return nil }
        let location = await QSIpLocation.getIpLocation()
        let version = await QSDeviceInfo.getDeviceOSVersion()
        return try encryptedContent(
            token: token, attribution: attribution, location: location,
            appVersion: QSDeviceInfo.getAppVersion(), deviceType: QSDeviceInfo.getDeviceType(),
            deviceModel: QSDeviceInfo.getDeviceModel(), deviceOSVersion: version
        )
    }
    #endif

    func encryptedContent(
        token: String, attribution: [String: Any], location: QSIpLocationModel?,
        appVersion: String, deviceType: String, deviceModel: String, deviceOSVersion: String
    ) throws -> String {
        let names = config.names
        let parameters: [String: Any] = [
            names.userId: userId,
            names.fcmId: fcmId,
            names.appVersion: appVersion,
            names.deviceType: deviceType,
            names.deviceModel: deviceModel,
            names.deviceOSVersion: deviceOSVersion,
            names.timezone: location?.timezone ?? "",
            names.locale: locale,
            names.ipCountry: location?.countryName ?? "",
            names.ipState: location?.regionName ?? "",
            names.ipCity: location?.cityName ?? "",
            names.ipAddress: location?.ip ?? "",
            names.pushState: pushState,
            names.attributionToken: token,
            names.attribution: attribution
        ]
        return try QSAesEncrypt.encrypt(
            secretKey: config.aesSecretKey, iv: config.aesIv,
            content: JSONParser.string(from: parameters)
        )
    }

    func upload(data: String) async -> Bool {
        var retry = AttributionReportRetry()
        while !Task.isCancelled {
            if await post(data: data) {
                QSLog.info(message: "归因数据上报成功。", tag: "QSAttributionReport")
                return true
            }
            let seconds = retry.nextDelay()
            QSLog.warning(message: "归因上报失败，\(seconds) 秒后重试。", tag: "QSAttributionReport")
            do {
                try await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            } catch {
                return false
            }
        }
        return false
    }

    private func post(data: String) async -> Bool {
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
        // NSNumber 也能表示布尔值，不能把 false 当成业务状态码 0。
        guard let json = response as? [String: Any], let code = json["code"] as? NSNumber,
              CFGetTypeID(code) != CFBooleanGetTypeID() else { return false }
        return code == 0
    }

    /// Properties

    let config: AttributionReportConfig
    let userId: String
    let fcmId: String
    let locale: String
    let pushState: Bool
}
