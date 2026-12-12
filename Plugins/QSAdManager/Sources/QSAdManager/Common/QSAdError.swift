import Foundation

public enum QSAdError: LocalizedError {
    case notConfigured, missingUnitID, consentRequired, invalidPresenter
    case busy, notReady, displayLimit, canceled, timeout
    case sdk(Error)

    /// Custom Funcs

    static func wrap(_ error: Error) -> Self {
        error as? Self ?? .sdk(error)
    }

    /// Properties

    public var errorDescription: String? {
        switch self {
        case .notConfigured: return "请先配置 QSAdManager"
        case .missingUnitID: return "缺少广告位 ID"
        case .consentRequired: return "当前无法请求广告"
        case .invalidPresenter: return "展示页面不可用"
        case .busy: return "已有展示或授权请求"
        case .notReady: return "广告尚未就绪"
        case .displayLimit: return "插屏已达到展示上限"
        case .canceled: return "请求已取消"
        case .timeout: return "等待广告加载超时"
        case .sdk(let error): return error.localizedDescription
        }
    }
}
