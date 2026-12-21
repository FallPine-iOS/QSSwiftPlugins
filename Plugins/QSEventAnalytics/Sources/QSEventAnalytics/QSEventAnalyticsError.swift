import Foundation

public enum QSEventAnalyticsError: LocalizedError, Sendable, Equatable {
    case notInitialized
    case invalidFirebaseEvent
    case invalidURL
    case invalidParameterNames
    case invalidFirebaseConfiguration
    case invalidEvent
    case duplicatePageInstance
    case staleTabRoot
    case userIdUnavailable
    case encoding
    case network
    case httpStatus(Int)
    case invalidResponse
    case businessCode(Int)
    case database
    case cleanupFailed
    case invalidExtraField
    case configurationSuperseded
    case corruptRecord
    case directLimit

    public var errorDescription: String? {
        switch self {
        case .notInitialized: "埋点插件未初始化。"
        case .invalidFirebaseEvent: "Firebase 事件名称或参数无效。"
        case .invalidURL: "埋点接口地址无效。"
        case .invalidParameterNames: "埋点字段名不能为空或重复。"
        case .invalidFirebaseConfiguration: "Firebase 配置缺失或无效。"
        case .invalidEvent: "请检查事件编码、名称、类型和扩展参数。"
        case .staleTabRoot: "Tab 根实例不匹配，重建根页面请先调用 resetTab。"
        case .duplicatePageInstance: "替换页面的实例标识已存在。"
        case .userIdUnavailable: "暂时无法获取用户标识。"
        case .encoding: "事件序列化失败。"
        case .network: "埋点网络请求失败。"
        case .httpStatus(let status): "埋点接口返回 HTTP \(status)。"
        case .invalidResponse: "埋点响应缺少有效的数字 code。"
        case .businessCode(let code): "埋点接口返回业务错误 \(code)。"
        case .corruptRecord: "已清理无法解析或标识不一致的事件记录。"
        case .directLimit: "数据库异常，API 直接发送已达到并发上限。"
        case .cleanupFailed: "历史事件清理未完成，当前没有可用的上报渠道。"
        case .configurationSuperseded: "初始化已被后续配置或停止采集操作取代。"
        case .invalidExtraField: "已忽略无效的事件扩展字段。"
        case .database: "埋点数据库操作失败。"
        }
    }
}
