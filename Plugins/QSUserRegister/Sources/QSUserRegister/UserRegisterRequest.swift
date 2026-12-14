import Foundation
import QSAesEncrypt
import QSDeviceInfo
import QSIpLocation
import QSJSONParser
import QSLog
import QSNetRequest
#if os(iOS) || os(macOS) || os(visionOS)
import QSAsaAttributionInfo
#endif

struct UserRegisterRequest: Sendable {
    /// Custom Funcs

    func run() async -> Bool {
        async let location = UserRegisterTimeout.value(seconds: 10) { await QSIpLocation.getIpLocation() }
        async let token = Self.attributionToken()
        let version = await QSDeviceInfo.getDeviceOSVersion()
        do {
            let data = try await encryptedContent(
                token: token, location: location, appVersion: QSDeviceInfo.getAppVersion(),
                deviceType: QSDeviceInfo.getDeviceType(), deviceModel: QSDeviceInfo.getDeviceModel(),
                deviceOSVersion: version
            )
            return await upload(data: data)
        } catch {
            QSLog.error(message: "注册数据序列化或加密失败，停止本次注册。", tag: "QSUserRegister")
            return false
        }
    }

    private static func attributionToken() async -> String? {
        #if os(iOS) || os(macOS) || os(visionOS)
        return await UserRegisterTimeout.value(seconds: 5) {
            await QSAsaAttributionInfo.getAttributionToken()
        }
        #else
        return nil
        #endif
    }

    func encryptedContent(
        token: String?, location: QSIpLocationModel?, appVersion: String,
        deviceType: String, deviceModel: String, deviceOSVersion: String
    ) throws -> String {
        let names = config.names
        var parameters: [String: Any] = [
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
            names.pushState: pushState
        ]
        if let token, !token.isEmpty {
            parameters[names.attributionToken] = token
        }
        return try QSAesEncrypt.encrypt(
            secretKey: config.aesSecretKey, iv: config.aesIv,
            content: JSONParser.string(from: parameters)
        )
    }

    func upload(data: String) async -> Bool {
        var retry = UserRegisterRetry()
        while !Task.isCancelled {
            // 网络层的 timeout 仅限制数据等待间隔，这里另设整次请求的期限。
            let success = await UserRegisterTimeout.value(seconds: 30) {
                await post(data: data)
            }
            if success == true {
                QSLog.info(message: "注册成功。", tag: "QSUserRegister")
                return true
            }
            guard !Task.isCancelled else { break }
            let seconds = retry.nextDelay()
            QSLog.warning(message: "注册请求失败，\(seconds) 秒后重试。", tag: "QSUserRegister")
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
                encoding: .json, headers: ["sct": config.aesSctToken], timeout: 30
            )
            return Self.isSuccess(statusCode: response.statusCode, response: response.value)
        } catch {
            return false
        }
    }

    static func isSuccess(statusCode: Int, response: Any) -> Bool {
        guard statusCode == 200, let json = response as? [String: Any],
              let code = json["code"] as? NSNumber,
              CFGetTypeID(code) != CFBooleanGetTypeID() else { return false }
        return code == 0
    }

    /// Properties

    let config: UserRegisterConfig
    let userId: String
    let fcmId: String
    let locale: String
    let pushState: Bool
}
