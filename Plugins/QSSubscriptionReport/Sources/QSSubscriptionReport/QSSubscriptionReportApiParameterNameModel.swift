import Foundation

/// 加密前的 11 个 JSON 字段名。所有名称均须非空且互不重复。
public struct QSSubscriptionReportApiParameterNameModel: Sendable {
    /// System Funcs

    public init(
        userId: String, fcmId: String, appVersion: String, deviceType: String,
        deviceModel: String, deviceOSVersion: String, locale: String, timezone: String,
        attributionToken: String, originTransactionId: String, originalPurchaseDateMs: String
    ) {
        self.userId = userId
        self.fcmId = fcmId
        self.appVersion = appVersion
        self.deviceType = deviceType
        self.deviceModel = deviceModel
        self.deviceOSVersion = deviceOSVersion
        self.locale = locale
        self.timezone = timezone
        self.attributionToken = attributionToken
        self.originTransactionId = originTransactionId
        self.originalPurchaseDateMs = originalPurchaseDateMs
    }

    /// Properties

    public let userId: String
    public let fcmId: String
    public let appVersion: String
    public let deviceType: String
    public let deviceModel: String
    public let deviceOSVersion: String
    public let locale: String
    public let timezone: String
    public let attributionToken: String
    public let originTransactionId: String
    public let originalPurchaseDateMs: String

    var keys: [String] {
        [userId, fcmId, appVersion, deviceType, deviceModel, deviceOSVersion,
         locale, timezone, attributionToken, originTransactionId, originalPurchaseDateMs]
    }

    var isValid: Bool {
        Set(keys).count == keys.count &&
            keys.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}
