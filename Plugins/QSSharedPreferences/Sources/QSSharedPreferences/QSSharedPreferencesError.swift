import Foundation

/// 共享空间初始化或 JSON 编解码失败。
public enum QSSharedPreferencesError: LocalizedError, Sendable {
    case invalidAppGroup
    case appGroupUnavailable
    case encodingFailed(Error)
    case decodingFailed(Error)

    /// Properties

    public var errorDescription: String? {
        switch self {
        case .invalidAppGroup:
            return "请传入有效的 App Group 标识。"
        case .appGroupUnavailable:
            return "无法访问共享存储，请检查当前 Target 的 App Groups 配置和签名。"
        case .encodingFailed:
            return "无法将对象编码为 JSON。"
        case .decodingFailed:
            return "无法将已保存的 JSON 解码为指定类型。"
        }
    }
}
