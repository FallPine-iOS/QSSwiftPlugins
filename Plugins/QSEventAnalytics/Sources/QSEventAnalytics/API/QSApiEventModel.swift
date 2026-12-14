import Foundation

/// 失败回调包含调用时的原始参数。无效事件也能保留缺失的字段。
public struct QSApiEventModel: Codable, Sendable, Equatable {
    public let sessionId: String
    public let code: String
    public let name: String?
    public let type: QSApiEventType?
    public let belongPage: String?
    public let timestamp: Int64
    public let extra: [String: QSEventValue]?

    var isValid: Bool {
        !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false &&
        type != nil && extra?.values.allSatisfy(\.isValid) != false
    }
}
