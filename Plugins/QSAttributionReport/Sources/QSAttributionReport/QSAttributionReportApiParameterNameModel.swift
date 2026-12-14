import Foundation

/// 对应加密前 JSON 的 15 个业务键名，Apple 归因字典内部的键保持原样。
public struct QSAttributionReportApiParameterNameModel: Sendable {
    /// System Funcs

    public init(
        userId: String, fcmId: String, appVersion: String, deviceType: String,
        deviceModel: String, deviceOSVersion: String, timezone: String, locale: String,
        ipCountry: String, ipState: String, ipCity: String, ipAddress: String,
        pushState: String, attributionToken: String, attribution: String
    ) {
        self.userId = userId
        self.fcmId = fcmId
        self.appVersion = appVersion
        self.deviceType = deviceType
        self.deviceModel = deviceModel
        self.deviceOSVersion = deviceOSVersion
        self.timezone = timezone
        self.locale = locale
        self.ipCountry = ipCountry
        self.ipState = ipState
        self.ipCity = ipCity
        self.ipAddress = ipAddress
        self.pushState = pushState
        self.attributionToken = attributionToken
        self.attribution = attribution
    }

    /// Properties

    public let userId: String
    public let fcmId: String
    public let appVersion: String
    public let deviceType: String
    public let deviceModel: String
    public let deviceOSVersion: String
    public let timezone: String
    public let locale: String
    public let ipCountry: String
    public let ipState: String
    public let ipCity: String
    public let ipAddress: String
    public let pushState: String
    public let attributionToken: String
    public let attribution: String

    var isValid: Bool {
        let keys = [
            userId, fcmId, appVersion, deviceType, deviceModel, deviceOSVersion, timezone,
            locale, ipCountry, ipState, ipCity, ipAddress, pushState, attributionToken, attribution
        ]
        return Set(keys).count == keys.count &&
            keys.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}
