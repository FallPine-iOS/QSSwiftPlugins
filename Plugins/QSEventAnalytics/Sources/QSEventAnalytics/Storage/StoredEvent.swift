import Foundation

/// 先保存业务快照，初始化后只补充目标配置。两个渠道共用同一主键。
struct StoredEvent: Codable, Sendable {
    /// Custom Funcs

    func matches(config: QSApiConfig) -> Bool {
        api == config.api && names == config.parameterNameModel
    }

    mutating func bind(api config: QSApiConfig?) {
        guard let config else { return }
        api = config.api
        names = config.parameterNameModel
        ignoreFailure = reliableID == nil && config.ignoreFailedEventCodes.contains(event.code)
    }

    /// Properties

    var eventID: String { reliableID ?? id.uuidString }

    /// 用缓存自身的映射验证最终将要发送的字节，不修复、重建或改写旧请求。
    var hasConsistentIdentity: Bool {
        guard event.extra?["event_id"] == .string(eventID) else { return false }
        guard let body else { return true }
        guard let names,
              let request = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let text = request[names.eventContent] as? String,
              let content = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let raw = content["event_id"] as? String else { return false }
        return raw == eventID
    }

    let id: UUID
    var api: String?
    var names: QSApiParameterNameModel?
    let event: QSApiEventModel
    let systemVersion: String
    let appVersion: String
    let environment: String
    var body: Data?
    var ignoreFailure: Bool?
    var reliableID: String?
    var apiOnly: Bool?
}
