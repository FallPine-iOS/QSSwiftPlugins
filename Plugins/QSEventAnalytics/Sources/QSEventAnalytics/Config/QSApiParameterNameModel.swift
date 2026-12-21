import Foundation

/// 全部字段使用业务接口给出的键名。
public struct QSApiParameterNameModel: Codable, Sendable, Equatable {
    public init(
        sessionId: String, uuid: String, eventCode: String, eventName: String,
        eventType: String, eventTime: String, userIp: String, countryCode: String,
        cityCode: String, systemVersion: String, appVersion: String, attrPage: String,
        eventContent: String, env: String
    ) {
        self.sessionId = sessionId
        self.uuid = uuid
        self.eventCode = eventCode
        self.eventName = eventName
        self.eventType = eventType
        self.eventTime = eventTime
        self.userIp = userIp
        self.countryCode = countryCode
        self.cityCode = cityCode
        self.systemVersion = systemVersion
        self.appVersion = appVersion
        self.attrPage = attrPage
        self.eventContent = eventContent
        self.env = env
    }

    func validate() throws {
        let keys = [sessionId, uuid, eventCode, eventName, eventType, eventTime, userIp,
                    countryCode, cityCode, systemVersion, appVersion, attrPage, eventContent, env]
        let trimmed = keys.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !trimmed.contains(""), Set(trimmed).count == keys.count else {
            throw QSEventAnalyticsError.invalidParameterNames
        }
    }

    public let sessionId, uuid, eventCode, eventName, eventType, eventTime: String
    public let userIp, countryCode, cityCode, systemVersion, appVersion: String
    public let attrPage, eventContent, env: String
}
